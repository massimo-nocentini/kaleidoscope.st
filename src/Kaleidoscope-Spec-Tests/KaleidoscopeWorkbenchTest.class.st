Class {
	#name : 'KaleidoscopeWorkbenchTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Spec-Tests',
	#package : 'Kaleidoscope-Spec-Tests'
}

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testPresetCatalogCoversChapters1To7AndEvaluatesAllPresetsCleanly [

	| presets fractalPresets |
	presets := KaleidoscopeExamples allPresets.
	self assert: presets size equals: 9.
	fractalPresets := presets select: [ :p | (p at: #isFractal) == true ].
	self assert: fractalPresets size equals: 3.

	presets do: [ :preset |
		| session evalRes |
		session := KaleidoscopeSession new.
		evalRes := session evaluate: (preset at: #source).
		self assert: evalRes irString notEmpty.
		(preset at: #isFractal) == true ifTrue: [
			| renderer form |
			renderer := KaleidoscopeMandelbrotRenderer new
				            session: session;
				            kernelFunctionName: (preset at: #kernel);
				            xMin: (preset at: #xMin);
				            xMax: (preset at: #xMax);
				            yMin: (preset at: #yMin);
				            yMax: (preset at: #yMax);
				            maxIterations: (preset at: #maxIterations);
				            palette: (preset at: #defaultPalette);
				            width: 32;
				            height: 24;
				            rowsPerTile: 8;
				            yourself.
			form := renderer renderForm.
			self assert: form extent equals: 32 @ 24 ] ]
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testWorkbenchPresenterEvaluatesStylesLLVMIRDisplaysASTSymbolsAndRendersFractal [

	| wb irStyled consoleStr form |
	wb := KaleidoscopeWorkbenchPresenter new.
	self assert: wb presetDropList items size equals: 9.

	wb selectPresetById: #ch6_ascii_mandelbrot.
	wb evaluateCurrentSource.
	irStyled := wb irPresenter text.
	self assert: (irStyled isKindOf: Text).
	self assert: (irStyled asString includesSubstring: 'define double @kal.fn.mandel(').
	consoleStr := wb consoleText text asString.
	self assert: (consoleStr includesSubstring: '*').
	self assert: wb astTreeTable roots notEmpty.
	self assert: wb symbolsTable items notEmpty.

	wb
		fractalWidth: 48;
		fractalHeight: 36;
		selectPresetById: #ch6_native_mandelbrot;
		selectPalette: #inferno;
		renderCurrentFractal.
	form := wb fractalImagePresenter image.
	self assert: form notNil.
	self assert: form extent equals: 48 @ 36.
	self assert: form depth equals: 32
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testInspectorExtensionsOnEvalResultASTNodeAndSessionBuildSpecPresenters [

	| builder session res astNode astPres irPres outPres symPres fractalRes formPres |
	builder := SpPresenter new.
	session := KaleidoscopeSession new.
	res := session evaluate: 'extern putchard(c); def inc(x) x + 1; putchard(75); inc(41)'.
	astNode := res astNodes second.

	astPres := astNode inspectionAST: builder.
	self assert: astPres roots size equals: 1.
	self assert: astPres roots first equals: astNode.

	irPres := res inspectionIR: builder.
	self assert: (irPres text asString includesSubstring: 'define double @kal.fn.inc(').

	outPres := res inspectionOutput: builder.
	self assert: (outPres text asString includesSubstring: '42.0').
	self assert: (outPres text asString includesSubstring: 'K').
	self assert: (res inspectionMandelbrotForm: builder) isNil.

	symPres := session inspectionSymbols: builder.
	self assert: symPres items notEmpty.

	session evaluate:
		'def binary> 10 (a b) b < a; def m2(x y) if (x * x + y * y) > 4 then 1 else 10'.
	fractalRes := (KaleidoscopeMandelbrotRenderer new
		               session: session;
		               kernelFunctionName: 'm2';
		               width: 16;
		               height: 12;
		               yourself) renderEvalResult.
	formPres := fractalRes inspectionMandelbrotForm: builder.
	self assert: formPres notNil.
	self assert: formPres image extent equals: 16 @ 12
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testWorkbenchExercisesAllPresetsOptLevelsBackendsPalettesAndErrorRecovery [

	| wb win backends |
	wb := KaleidoscopeWorkbenchPresenter new.
	wb
		fractalWidth: 24;
		fractalHeight: 16.
	win := wb open.
	[
		backends := KaleidoscopeSession isOrcExecutionAvailable
			            ifTrue: #( #interpreter #orc )
			            ifFalse: #( #interpreter ).

		"1. Evaluate all 8 presets while cycling backends (-O0..-O3) and rendering all 4 palettes"
		KaleidoscopeExamples allPresets withIndexDo: [ :preset :idx |
			wb selectBackend: (backends at: (idx - 1 \\ backends size) + 1).
			wb selectOptimizationLevel: idx - 1 \\ 4.
			wb selectPresetById: (preset at: #id).
			wb evaluateCurrentSource.
			self deny: (wb consoleText text asString beginsWith: 'ERROR').
			(preset at: #isFractal) == true ifTrue: [
				KaleidoscopeMandelbrotRenderer availablePalettes do: [ :pal |
					wb selectPalette: pal.
					wb renderCurrentFractal.
					self deny: (wb consoleText text asString beginsWith: 'FRACTAL ERROR').
					self assert: (wb consoleText text asString includesSubstring: pal asString).
					self assert: wb fractalImagePresenter image extent equals: 24 @ 16 ] ] ].

		"2. Non-fractal preset with 2-arg binary operator (ch7_mutable_fib defines binary:) must NOT hijack binary: as a fractal kernel"
		wb resetSession.
		wb selectPresetById: #ch7_mutable_fib.
		wb renderCurrentFractal.
		self assert: (wb consoleText text asString beginsWith: 'FRACTAL ERROR [KaleidoscopeCodegenError]:').
		self deny: (wb statusBar label asString includesSubstring: 'binary:').

		"3. Syntax, codegen, and execution-limit errors in editor update console cleanly without crashing Spec2 UI"
		wb session maxCallDepth: 16.
		{
			('def broken(x' -> 'KaleidoscopeSyntaxError').
			('unknown_callee(1, 2)' -> 'KaleidoscopeCodegenError').
			('def runaway(x) runaway(x + 1) + runaway(x + 2); runaway(0)' -> 'KaleidoscopeExecutionLimitError') }
			do: [ :assoc |
				wb sourceEditor text: assoc key.
				wb evaluateCurrentSource.
				self assert: (wb consoleText text asString includesSubstring: 'ERROR [' , assoc value , ']').
				wb renderCurrentFractal.
				self assert: (wb consoleText text asString includesSubstring: 'FRACTAL ERROR [' , assoc value , ']') ] ]
		ensure: [ [ win close ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testInjectedSessionSyncsToolbarControlsAndIsNotDisposedOnWindowClose [

	| customSession wb win wbOn winOn |
	customSession := KaleidoscopeSession new
		                 backend: #interpreter;
		                 optimizationLevel: 1;
		                 yourself.
	customSession evaluate: 'def my_fn(x) x * 10'.

	wb := KaleidoscopeWorkbenchPresenter new
		      session: customSession;
		      yourself.
	self deny: wb ownsSession.
	win := wb open.
	[
		self assert: wb backendDropList selectedItem equals: #interpreter.
		self assert: wb optLevelDropList selectedItem equals: 1.
		self assert: (wb symbolsTable items anySatisfy: [ :row | row second = 'my_fn' ]) ]
		ensure: [ [ win close ] on: Error do: [ :ignore | ] ].

	"Closing the workbench window must NOT dispose an injected session"
	self assert: (customSession definitions includesKey: 'my_fn').
	self assert: (customSession evaluate: 'my_fn(4.2)') value equals: 42.0.

	"Also support Spec2 standard KaleidoscopeWorkbenchPresenter on: customSession"
	wbOn := KaleidoscopeWorkbenchPresenter on: customSession.
	self deny: wbOn ownsSession.
	winOn := wbOn open.
	[
		self assert: wbOn backendDropList selectedItem equals: #interpreter.
		self assert: wbOn optLevelDropList selectedItem equals: 1 ]
		ensure: [ [ winOn close ] on: Error do: [ :ignore | ] ].
	self assert: (customSession definitions includesKey: 'my_fn').
	customSession dispose
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testSelectingPresetDoesNotResetSessionDefinitionsOrCustomOperators [

	| customSession wb |
	customSession := KaleidoscopeSession new
		                 backend: #interpreter;
		                 optimizationLevel: 1;
		                 yourself.
	customSession evaluate: 'def my_fn(x) x * 10; def binary @ 45 (a b) a * 100 + b'.

	wb := KaleidoscopeWorkbenchPresenter on: customSession.
	wb selectPresetById: #ch2_polynomials.
	wb selectPresetById: #ch6_native_mandelbrot.

	self assert: (customSession definitions includesKey: 'my_fn').
	self assert: (customSession definitions includesKey: 'binary@').
	self assert: (customSession binaryPrecedence at: '@') equals: 45.

	wb sourceEditor text: 'my_fn(3) + (4 @ 5)'.
	wb evaluateCurrentSource.
	self assert: wb lastResult notNil.
	self assert: wb lastResult value equals: 435.0.

	wb resetSession.
	self deny: (customSession definitions includesKey: 'my_fn').
	customSession dispose
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testFailedEvaluationClearsLastResultAndReplacesStaleIRAndASTPanes [

	| wb |
	wb := KaleidoscopeWorkbenchPresenter new.
	[
		wb sourceEditor text: 'def valid_fn(x) x + 41; valid_fn(1)'.
		wb evaluateCurrentSource.
		self assert: wb lastResult notNil.
		self assert: wb lastResult value equals: 42.0.
		self assert: (wb irPresenter text asString includesSubstring: '@kal.fn.valid_fn').
		self assert: wb astTreeTable roots notEmpty.

		"Evaluating a broken script must clear lastResult and remove stale IR & AST panes"
		wb sourceEditor text: '1 + ;'.
		wb evaluateCurrentSource.
		self assert: wb lastResult isNil.
		self assert: wb astTreeTable roots isEmpty.
		self deny: (wb irPresenter text asString includesSubstring: '@kal.fn.valid_fn').
		self assert: (wb consoleText text asString beginsWith: 'ERROR [KaleidoscopeSyntaxError]:').

		"Same stale-pane clearing on failed renderCurrentFractal and resetSession"
		wb selectPresetById: #ch6_native_mandelbrot.
		wb fractalWidth: 16; fractalHeight: 12.
		wb renderCurrentFractal.
		self assert: wb lastResult notNil.
		self assert: wb astTreeTable roots notEmpty.

		wb sourceEditor text: '1 + ;'.
		wb renderCurrentFractal.
		self assert: wb lastResult isNil.
		self assert: wb astTreeTable roots isEmpty.
		self deny: (wb irPresenter text asString includesSubstring: '@kal.fn.mandelconverge') ]
		ensure: [ [ wb session dispose ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testWorkbenchSupportsDwarfDebugToggleObjectInspectionAndResponsiveToolbar [

	| wb win winMorph summaryNoDwarf summaryWithDwarf tmpDir exportedRef exportedBytes |
	wb := KaleidoscopeWorkbenchPresenter new.
	win := wb open.
	[
		"1. 9th preset Ch. 8-9 exists and loads cleanly"
		self assert: wb presetDropList items size equals: 9.
		wb selectPresetById: #ch8_9_object_and_dwarf.
		self assert: ((wb sourceEditor text asString) includesSubstring: 'def average(').

		"2. 5th notebook tab displays Chapter 8 relocatable .o & target inspection"
		self assert: wb notebook pages size equals: 5.
		wb selectObjectTarget: #host.
		wb compileCurrentObject.
		summaryNoDwarf := wb objectSummaryPresenter text asString.
		self assert: (summaryNoDwarf includesSubstring: 'Target Triple:').
		self assert: (summaryNoDwarf includesSubstring: 'DWARF Debug Info: absent').
		self assert: (summaryNoDwarf includesSubstring: 'define double @average(').

		"3. Toggling DWARF -g checkbox updates session debugInfo, LLVM IR pane, and .o DWARF sections"
		self deny: wb session debugInfo.
		wb debugCheckBox state: true.
		self assert: wb session debugInfo.
		wb evaluateCurrentSource.
		self assert: (wb irPresenter text asString includesSubstring: '!llvm.dbg.cu').
		self assert: (wb irPresenter text asString includesSubstring: 'distinct !DISubprogram(').

		wb compileCurrentObject.
		summaryWithDwarf := wb objectSummaryPresenter text asString.
		(KaleidoscopeSession isOrcExecutionAvailable or: [
			 KaleidoscopeObjectCompiler findLlcExecutable notNil ]) ifTrue: [
			self assert: (summaryWithDwarf includesSubstring: 'DWARF Debug Info: present').
			tmpDir := FileLocator temp / ('kal_wb_export_' , UUID new asString36).
			tmpDir ensureCreateDirectory.
			[
				exportedRef := wb exportCurrentObjectTo: tmpDir / 'wb_ch89.o'.
				self assert: exportedRef exists.
				exportedBytes := exportedRef binaryReadStreamDo: [ :s | s contents ].
				self assert: exportedBytes size > 64.
				self assert: (KaleidoscopeObjectCompiler objectHasDwarfDebugSections: exportedBytes) ]
				ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ] ].

		"Cross-target selection updates Object & DWARF tab cleanly (even offline for target triple/IR)"
		#( #x86_64 #aarch64 #'arm64-apple-darwin' #wasm64 ) do: [ :tgt |
			wb selectObjectTarget: tgt.
			wb compileCurrentObject.
			self assert: (wb objectSummaryPresenter text asString includesSubstring: 'Target Triple:') ].

		"4. Responsive toolbar: at 920 px half-screen width, EVERY toolbar control is 100% visible and unclipped"
		win extent: 920 @ 700.
		World doOneCycleNow.
		winMorph := win adapter widget.
		winMorph extent: 920 @ 700.
		winMorph fullBounds.
		World doOneCycleNow.
		{
			wb presetDropList.
			wb backendDropList.
			wb optLevelDropList.
			wb debugCheckBox.
			wb paletteDropList.
			wb objectTargetDropList.
			wb evaluateButton.
			wb renderFractalButton.
			wb compileObjectButton.
			wb resetSessionButton } do: [ :presenter |
			| m |
			m := presenter adapter widget.
			self
				assert: m width >= 24
				description: presenter printString , ' collapsed to width ' , m width asString.
			self
				assert: m bounds left >= winMorph bounds left
				description: presenter printString , ' clipped on left'.
			self
				assert: m bounds right <= (winMorph bounds right + 2)
				description: presenter printString , ' clipped past 920px right edge (right='
					, m bounds right asString , ', winRight=' , winMorph bounds right asString , ')' ] ]
		ensure: [ [ win close ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testWorkbenchCompileAndExportObjectClearStaleReportOnSyntaxAndCodegenErrors [

	| wb |
	wb := KaleidoscopeWorkbenchPresenter new.
	[
		wb sourceEditor text: 'def valid_obj_fn(x) x + 41; valid_obj_fn(1)'.

		"1. Exercise every target with DWARF -g toggled off and on"
		#( false true ) do: [ :dwarfFlag |
			wb debugCheckBox state: dwarfFlag.
			self assert: wb session debugInfo equals: dwarfFlag.
			KaleidoscopeObjectCompiler supportedTargets do: [ :tgt |
				| summary |
				wb selectObjectTarget: tgt.
				wb compileCurrentObject.
				summary := wb objectSummaryPresenter text asString.
				self assert: (summary includesSubstring: 'define double @valid_obj_fn(').
				self assert: (summary includesSubstring: (dwarfFlag
						  ifTrue: [ 'DWARF Debug Info: present' ]
						  ifFalse: [ 'DWARF Debug Info: absent' ])).
				self
					assert: (summary includesSubstring: '!llvm.dbg.cu')
					equals: dwarfFlag ] ].

		"2. Broken syntax or top-level main_expr collision on Compile .o clears stale .o report and never claims Offline Target IR"
		wb selectObjectTarget: #host.
		wb compileCurrentObject.
		self assert: (wb objectSummaryPresenter text asString includesSubstring: '@valid_obj_fn').

		wb sourceEditor text: 'def main_expr(x) x; 1;'.
		wb compileCurrentObject.
		self assert: (wb consoleText text asString beginsWith: 'OBJECT ERROR [KaleidoscopeCodegenError]:').
		self deny: (wb objectSummaryPresenter text asString includesSubstring: '@valid_obj_fn').
		self deny: (wb objectSummaryPresenter text asString includesSubstring: 'Offline Target IR').
		self assert: (wb objectSummaryPresenter text asString includesSubstring: 'OBJECT ERROR [KaleidoscopeCodegenError]:').

		wb selectObjectTarget: #wasm64.
		[
			| prevLlc |
			prevLlc := [ OSEnvironment current at: 'LLC_BINARY' ifAbsent: [ nil ] ]
				           on: Error
				           do: [ nil ].
			[
				[ OSEnvironment current at: 'LLC_BINARY' put: '/nonexistent_llc_wb_offline_probe' ]
					on: Error
					do: [ :ignore | ].
				wb sourceEditor text: 'def offline_ok(x) x + 2;'.
				wb compileCurrentObject.
				self assert: (wb objectSummaryPresenter text asString includesSubstring: 'Offline Target IR').
				self assert: (wb objectSummaryPresenter text asString includesSubstring: 'define double @offline_ok(') ]
				ensure: [
					[
						prevLlc
							ifNil: [ OSEnvironment current removeKey: 'LLC_BINARY' ]
							ifNotNil: [ :v | OSEnvironment current at: 'LLC_BINARY' put: v ] ]
						on: Error
						do: [ :ignore | ] ] ] value.

		wb selectObjectTarget: #host.
		wb sourceEditor text: 'def valid_obj_fn(x) x + 41;'.
		wb compileCurrentObject.
		self assert: (wb objectSummaryPresenter text asString includesSubstring: '@valid_obj_fn').

		wb sourceEditor text: '1 + ;'.
		wb compileCurrentObject.
		self assert: (wb consoleText text asString beginsWith: 'OBJECT ERROR [KaleidoscopeSyntaxError]:').
		self deny: (wb objectSummaryPresenter text asString includesSubstring: '@valid_obj_fn').
		self assert: (wb objectSummaryPresenter text asString includesSubstring: 'OBJECT ERROR [KaleidoscopeSyntaxError]:').
		self deny: (wb objectTabPresenter summaryLabel label asString includesSubstring: ' B)').

		"3. Recover, then trigger codegen error on Export .o button action"
		wb sourceEditor text: 'def valid_obj_fn(x) x + 41;'.
		wb compileCurrentObject.
		self assert: (wb objectSummaryPresenter text asString includesSubstring: '@valid_obj_fn').

		wb sourceEditor text: 'def llvmir_bad_export(x) x;'.
		self assert: wb exportCurrentObjectToDefaultPath isNil.
		self assert: (wb consoleText text asString beginsWith: 'EXPORT ERROR [KaleidoscopeCodegenError]:').
		self deny: (wb objectSummaryPresenter text asString includesSubstring: '@valid_obj_fn').
		self assert: (wb objectSummaryPresenter text asString includesSubstring: 'EXPORT ERROR [KaleidoscopeCodegenError]:').
		self deny: (wb objectTabPresenter summaryLabel label asString includesSubstring: ' B)').

		"4. Reset clears both summaryCode and summaryLabel on Object & DWARF tab"
		wb sourceEditor text: 'def valid_obj_fn(x) x + 41;'.
		wb compileCurrentObject.
		wb resetSession.
		self assert: wb objectSummaryPresenter text asString equals: 'Session reset.'.
		self
			assert: wb objectTabPresenter summaryLabel label asString
			equals: 'Chapter 8–9 Relocatable Object (.o) & DWARF Inspector' ]
		ensure: [ [ wb session dispose ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testOpenedWorkbenchTwoRowToolbarHasFullControlHeightsAndDisjointRows [

	| wb win winMorph row1Controls row2Controls row1Bottom row2Top |
	wb := KaleidoscopeWorkbenchPresenter new.
	win := wb open.
	[
		winMorph := win adapter widget.
		winMorph
			bounds: (16 @ 36 corner: 956 @ 1048);
			layoutChanged;
			fullBounds.
		World doOneCycleNow.

		row1Controls := {
			                wb presetDropList.
			                wb backendDropList.
			                wb optLevelDropList.
			                wb debugCheckBox }.
		row2Controls := {
			                wb paletteDropList.
			                wb objectTargetDropList.
			                wb evaluateButton.
			                wb renderFractalButton.
			                wb compileObjectButton.
			                wb resetSessionButton }.

		(row1Controls , row2Controls) do: [ :presenter |
			| m |
			m := presenter adapter widget.
			self
				assert: m width >= 24
				description: presenter printString , ' collapsed to width ' , m width asString.
			self
				assert: m height >= 20
				description: presenter printString , ' collapsed vertically to height ' , m height asString ].

		row1Bottom := (row1Controls collect: [ :p | p adapter widget bounds bottom ]) max.
		row2Top := (row2Controls collect: [ :p | p adapter widget bounds top ]) min.
		self
			assert: row1Bottom <= (row2Top + 1)
			description: 'Toolbar Row 1 overlapped Row 2 (row1Bottom=' , row1Bottom asString
				, ', row2Top=' , row2Top asString , ')'.
		wb debugCheckBox adapter widget submorphs do: [ :sub |
			self
				assert: (wb debugCheckBox adapter widget bounds containsRect: sub bounds)
				description: 'DWARF -g checkbox submorph ' , sub class name
					, ' fell outside checkbox bounds (' , sub bounds printString
					, ' vs ' , wb debugCheckBox adapter widget bounds printString , ')' ] ]
		ensure: [ [ win close ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeWorkbenchTest >> testBrowserScriptAndExampleLaunchersMatchSingleCalypsoScriptAndCloseCleanly [

	| openMethod examplePragmas expectedSelectors expectedExtent nonSlotUnitCount beforeUnits openedPresenters wbPlain wbMandel wbAscii wbSeahorse wbJulia wbCh89 |
	openMethod := KaleidoscopeWorkbenchPresenter class >> #open.
	self assert: (openMethod hasPragmaNamed: #script).
	self deny: (openMethod hasPragmaNamed: #example).
	self deny: (openMethod hasPragmaNamed: #sampleInstance).

	expectedSelectors := #(
		#exampleOpenAsciiMandelbrot
		#exampleOpenChapter8And9ObjectAndDwarf
		#exampleOpenJuliaSetFractal
		#exampleOpenNativeMandelbrot
		#exampleOpenSeahorseValleyZoom ).
	examplePragmas := Pragma allNamed: #example in: KaleidoscopeWorkbenchPresenter class.
	self assert: examplePragmas size equals: 5.
	self
		assert: (examplePragmas collect: [ :p | p method selector ]) sorted asArray
		equals: expectedSelectors.

	(Smalltalk globals includesKey: #ClyClassScript) ifTrue: [
		| scriptClasses matchingScriptsFor coreExampleSelectors |
		scriptClasses := (Smalltalk globals at: #ClyClassScript) allSubclasses
			                 select: [ :c | c isAbstract not ].
		matchingScriptsFor := [ :aMethod |
			                      scriptClasses select: [ :c |
				                      (c canBeProvidedByMethod: aMethod) and: [
					                      c isImplementedByMethod: aMethod ] ] ].
		coreExampleSelectors := ((Pragma allNamed: #example in: KaleidoscopeExamples class)
			                         collect: [ :p | p method selector ]) asSet.
		self assert: coreExampleSelectors size equals: 10.
		KaleidoscopeExamples class methodDict valuesDo: [ :m |
			| matches |
			matches := matchingScriptsFor value: m.
			(coreExampleSelectors includes: m selector)
				ifTrue: [
					self
						assert: matches size = 1
						description: m printString , ' matched ' , matches printString ]
				ifFalse: [
					self
						assert: matches isEmpty
						description: 'Unexpected Calypso script on ' , m printString , ': ' , matches printString ] ].
		KaleidoscopeWorkbenchPresenter class methodDict valuesDo: [ :m |
			| matches |
			matches := matchingScriptsFor value: m.
			(m selector == #open or: [ expectedSelectors includes: m selector ])
				ifTrue: [
					self
						assert: matches size = 1
						description: m printString , ' matched ' , matches printString ]
				ifFalse: [
					self
						assert: matches isEmpty
						description: 'Unexpected Calypso script on ' , m printString , ': ' , matches printString ] ] ].

	expectedExtent := KaleidoscopeSession isOrcExecutionAvailable
		                  ifTrue: [ 320 @ 240 ]
		                  ifFalse: [ 24 @ 18 ].
	nonSlotUnitCount := [
		                    | stats |
		                    stats := LLVMOrcEngine default registryStats.
		                    (stats at: #activeUnits) - (stats at: #liveCount) ].
	beforeUnits := 0.
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		LLVMOrcEngine default isEnabled ifFalse: [ LLVMOrcEngine default enable ].
		LLVMOrcEngine default reclaim.
		beforeUnits := nonSlotUnitCount value ].

	openedPresenters := OrderedCollection new.
	[
		wbPlain := KaleidoscopeWorkbenchPresenter open.
		openedPresenters add: wbPlain.
		self assert: wbPlain window notNil.
		self assert: wbPlain ownsSession.

		wbMandel := KaleidoscopeWorkbenchPresenter exampleOpenNativeMandelbrot.
		openedPresenters add: wbMandel.
		self assert: wbMandel notebook selectedPageIndex equals: 2.
		self assert: wbMandel selectedPalette equals: #classicTwilight.
		self assert: wbMandel fractalImagePresenter image notNil.
		self assert: wbMandel fractalImagePresenter image extent equals: expectedExtent.

		wbAscii := KaleidoscopeWorkbenchPresenter exampleOpenAsciiMandelbrot.
		openedPresenters add: wbAscii.
		self assert: wbAscii notebook selectedPageIndex equals: 1.
		self assert: (wbAscii irPresenter text asString includesSubstring: '@kal.fn.mandel').
		self assert: (wbAscii consoleText text asString includesSubstring: '*').

		wbSeahorse := KaleidoscopeWorkbenchPresenter exampleOpenSeahorseValleyZoom.
		openedPresenters add: wbSeahorse.
		self assert: wbSeahorse notebook selectedPageIndex equals: 2.
		self assert: wbSeahorse selectedPalette equals: #inferno.
		self assert: wbSeahorse fractalImagePresenter image notNil.
		self assert: wbSeahorse fractalImagePresenter image extent equals: expectedExtent.

		wbJulia := KaleidoscopeWorkbenchPresenter exampleOpenJuliaSetFractal.
		openedPresenters add: wbJulia.
		self assert: wbJulia notebook selectedPageIndex equals: 2.
		self assert: wbJulia selectedPalette equals: #ocean.
		self assert: wbJulia fractalImagePresenter image notNil.
		self assert: wbJulia fractalImagePresenter image extent equals: expectedExtent.

		wbCh89 := KaleidoscopeWorkbenchPresenter exampleOpenChapter8And9ObjectAndDwarf.
		openedPresenters add: wbCh89.
		self assert: wbCh89 notebook selectedPageIndex equals: 5.
		self assert: wbCh89 session debugInfo.
		self assert: (wbCh89 irPresenter text asString includesSubstring: '!llvm.dbg.cu').
		self assert: (wbCh89 objectSummaryPresenter text asString includesSubstring: 'DWARF Debug Info: present').
		self assert: (wbCh89 objectSummaryPresenter text asString includesSubstring: 'define double @average(').

		openedPresenters do: [ :wb |
			| console |
			self assert: wb window notNil.
			self
				assert: wb window isOpen
				description: 'Expected Workbench window to remain open after launcher returned'.
			self assert: wb ownsSession.
			wb == wbPlain ifFalse: [
				self
					assert: wb session definitions notEmpty
					description: 'Expected launched Workbench session definitions to remain populated' ].
			console := wb consoleText text asString.
			#( 'ERROR' 'FRACTAL ERROR' 'OBJECT ERROR' 'EXPORT ERROR' ) do: [ :errPrefix |
				self
					deny: (console beginsWith: errPrefix)
					description: 'Unexpected error console output: ' , console ] ] ]
		ensure: [
			openedPresenters do: [ :wb |
				[ wb window ifNotNil: [ :w | w close ] ]
					on: Error
					do: [ :ignore | ] ] ].

	openedPresenters do: [ :wb |
		self deny: wb window isOpen.
		self assert: wb session definitions isEmpty ].

	"Curtailment check: an error raised mid-configuration closes the partially opened window and disposes its session"
	[
		| leakedWb caught |
		leakedWb := nil.
		caught := nil.
		[
			KaleidoscopeWorkbenchPresenter openConfiguredWith: [ :w |
				leakedWb := w.
				w open.
				w session evaluate: 'def boom_fn(x) x + 1;'.
				self assert: w window isOpen.
				Error signal: 'simulated configuration failure' ] ]
			on: Error
			do: [ :ex | caught := ex ].
		self assert: caught notNil.
		self assert: leakedWb notNil.
		self deny: leakedWb window isOpen.
		self assert: leakedWb session definitions isEmpty ] value.

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		LLVMOrcEngine default reclaim.
		self assert: nonSlotUnitCount value equals: beforeUnits.
		self assert: (LLVMOrcEngine default registryStats at: #retiredPendingUnits) equals: 0.
		self assert: (LLVMOrcEngine default activeUnits noneSatisfy: [ :u |
				 (u name ifNil: [ '' ]) beginsWith: 'kaleidoscope' ]) ]
]




