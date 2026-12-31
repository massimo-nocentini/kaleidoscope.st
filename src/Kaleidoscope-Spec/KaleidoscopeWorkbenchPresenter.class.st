"
I am the interactive Spec2 Workbench for `kaleidoscope.st` (Chapters 1–9 + Live LLVM 23 ORC JIT + Row-Tiled Mandelbrot/Julia Fractal Canvas + Relocatable `.o` & DWARF Debug Inspector).

Open via `KaleidoscopeWorkbenchPresenter open` (`<script>`), **World Menu > Tools > Kaleidoscope LLVM Workbench**, or any of the 5 one-click `<example>` showcase launchers on the class side:
- `KaleidoscopeWorkbenchPresenter exampleOpenNativeMandelbrot`
- `KaleidoscopeWorkbenchPresenter exampleOpenAsciiMandelbrot`
- `KaleidoscopeWorkbenchPresenter exampleOpenSeahorseValleyZoom`
- `KaleidoscopeWorkbenchPresenter exampleOpenJuliaSetFractal`
- `KaleidoscopeWorkbenchPresenter exampleOpenChapter8And9ObjectAndDwarf`
"
Class {
	#name : 'KaleidoscopeWorkbenchPresenter',
	#superclass : 'SpPresenter',
	#instVars : [
		'session',
		'ownsSession',
		'currentPreset',
		'lastResult',
		'lastObjectBytes',
		'fractalWidth',
		'fractalHeight',
		'presetDropList',
		'backendDropList',
		'optLevelDropList',
		'debugCheckBox',
		'paletteDropList',
		'objectTargetDropList',
		'evaluateButton',
		'renderFractalButton',
		'compileObjectButton',
		'resetSessionButton',
		'sourceEditor',
		'consoleText',
		'notebook',
		'irPresenter',
		'fractalImagePresenter',
		'astTreeTable',
		'symbolsTable',
		'objectTabPresenter',
		'statusBar'
	],
	#category : 'Kaleidoscope-Spec',
	#package : 'Kaleidoscope-Spec'
}

{ #category : 'world menu' }
KaleidoscopeWorkbenchPresenter class >> menuCommandOn: aBuilder [

	<worldMenu>
	(aBuilder item: #KaleidoscopeLLVMWorkbench)
		label: 'Kaleidoscope LLVM Workbench';
		parent: #Tools;
		order: 63;
		action: [ self open ];
		help: 'Interactive Kaleidoscope Chapters 1–9 compiler, LLVM IR X-Ray viewer, live ORC Mandelbrot fractal canvas, and .o/DWARF inspector';
		iconName: #smallDoIt
]

{ #category : 'presenter factories' }
KaleidoscopeWorkbenchPresenter class >> newASTTreeTableOn: aBuilder roots: aNodeCollection [

	^ aBuilder newTreeTable
		  addColumn: (SpStringTableColumn
				   title: 'AST Node'
				   evaluated: [ :node | node astLabel ]);
		  addColumn: ((SpStringTableColumn
				    title: 'Location'
				    evaluated: [ :node |
					    node location
						    ifNil: [ '-' ]
						    ifNotNil: [ :loc | loc printString ] ]) width: 90);
		  children: [ :node | node children ];
		  roots: aNodeCollection;
		  yourself
]

{ #category : 'presenter factories' }
KaleidoscopeWorkbenchPresenter class >> newSessionSymbolsTableOn: aBuilder rows: aRowsArray [

	^ aBuilder newTable
		  addColumn: ((SpStringTableColumn
				    title: 'Kind'
				    evaluated: [ :row | row first ]) width: 110);
		  addColumn: ((SpStringTableColumn
				    title: 'Symbol'
				    evaluated: [ :row | row second ]) width: 180);
		  addColumn: (SpStringTableColumn
				   title: 'Signature / Info'
				   evaluated: [ :row | row third ]);
		  items: aRowsArray;
		  yourself
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter class >> defaultExampleFractalExtent [

	^ KaleidoscopeSession isOrcExecutionAvailable
		  ifTrue: [ 320 @ 240 ]
		  ifFalse: [ 24 @ 18 ]
]

{ #category : 'examples' }
KaleidoscopeWorkbenchPresenter class >> exampleOpenAsciiMandelbrot [

	<example>
	^ self openConfiguredWith: [ :wb |
		  wb open.
		  wb
			  selectOptimizationLevel: 2;
			  selectPresetById: #ch6_ascii_mandelbrot;
			  evaluateCurrentSource.
		  wb notebook selectPageIndex: 1 ]
]

{ #category : 'examples' }
KaleidoscopeWorkbenchPresenter class >> exampleOpenChapter8And9ObjectAndDwarf [

	<example>
	^ self openConfiguredWith: [ :wb |
		  wb open.
		  wb debugCheckBox state: true.
		  wb session debugInfo: true.
		  wb
			  selectOptimizationLevel: 2;
			  selectObjectTarget: #host;
			  selectPresetById: #ch8_9_object_and_dwarf;
			  evaluateCurrentSource;
			  compileCurrentObject ]
]

{ #category : 'examples' }
KaleidoscopeWorkbenchPresenter class >> exampleOpenJuliaSetFractal [

	<example>
	^ self
		  openFractalPresetWithId: #ch7_julia_fractal
		  palette: #ocean
]

{ #category : 'examples' }
KaleidoscopeWorkbenchPresenter class >> exampleOpenNativeMandelbrot [

	<example>
	^ self
		  openFractalPresetWithId: #ch6_native_mandelbrot
		  palette: #classicTwilight
]

{ #category : 'examples' }
KaleidoscopeWorkbenchPresenter class >> exampleOpenSeahorseValleyZoom [

	<example>
	^ self
		  openFractalPresetWithId: #ch6_seahorse_zoom
		  palette: #inferno
]

{ #category : 'instance creation' }
KaleidoscopeWorkbenchPresenter class >> open [

	<script>
	^ self new
		  open;
		  yourself
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter class >> openConfiguredWith: aConfigurationBlock [

	| wb |
	wb := self new.
	[ aConfigurationBlock value: wb ]
		ifCurtailed: [
			[ wb window ifNotNil: [ :w | w close ] ]
				on: Error
				do: [ :ignore | ].
			[ wb ownsSession ifTrue: [ wb session dispose ] ]
				on: Error
				do: [ :ignore | ] ].
	^ wb
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter class >> openFractalPresetWithId: aPresetIdSymbol palette: aPaletteSymbol [

	| ext |
	ext := self defaultExampleFractalExtent.
	^ self openConfiguredWith: [ :wb |
		  wb
			  fractalWidth: ext x;
			  fractalHeight: ext y.
		  wb open.
		  wb
			  selectOptimizationLevel: 3;
			  selectPresetById: aPresetIdSymbol;
			  selectPalette: aPaletteSymbol;
			  renderCurrentFractal ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> astTreeTable [

	^ astTreeTable
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> backendDropList [

	^ backendDropList
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> compileObjectButton [

	^ compileObjectButton
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> evaluateButton [

	^ evaluateButton
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> renderFractalButton [

	^ renderFractalButton
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> resetSessionButton [

	^ resetSessionButton
]

{ #category : 'initialization' }
KaleidoscopeWorkbenchPresenter >> connectPresenters [

	presetDropList whenSelectedItemChangedDo: [ :preset |
		preset ifNotNil: [ self loadPreset: preset ] ].
	backendDropList whenSelectedItemChangedDo: [ :be |
		be ifNotNil: [ self session backend: be ] ].
	optLevelDropList whenSelectedItemChangedDo: [ :lvl |
		lvl ifNotNil: [ self session optimizationLevel: lvl ] ].
	debugCheckBox whenChangedDo: [ :flag |
		self session debugInfo: flag == true ].
	evaluateButton action: [ self evaluateCurrentSource ].
	renderFractalButton action: [ self renderCurrentFractal ].
	compileObjectButton action: [ self compileCurrentObject ].
	resetSessionButton action: [ self resetSession ].
	objectTabPresenter exportButton action: [ self exportCurrentObjectToDefaultPath ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> consoleText [

	^ consoleText
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> debugCheckBox [

	^ debugCheckBox
]

{ #category : 'layout' }
KaleidoscopeWorkbenchPresenter >> defaultLayout [

	| rowHeight toolbarRow1 toolbarRow2 leftSplit mainSplit |
	rowHeight := self class toolbarHeight.
	toolbarRow1 := SpBoxLayout newLeftToRight
		               spacing: 6;
		               vAlignCenter;
		               add: (self newLabel label: 'Preset:') expand: false;
		               add: presetDropList expand: true;
		               add: (self newLabel label: 'Backend:') expand: false;
		               add: backendDropList width: 102;
		               add: (self newLabel label: 'Opt:') expand: false;
		               add: optLevelDropList width: 64;
		               add: debugCheckBox expand: false;
		               yourself.
	toolbarRow2 := SpBoxLayout newLeftToRight
		               spacing: 6;
		               vAlignCenter;
		               add: (self newLabel label: 'Palette:') expand: false;
		               add: paletteDropList width: 126;
		               add: (self newLabel label: 'Target:') expand: false;
		               add: objectTargetDropList width: 142;
		               add: evaluateButton expand: false;
		               add: renderFractalButton expand: false;
		               add: compileObjectButton expand: false;
		               add: resetSessionButton expand: false;
		               yourself.
	leftSplit := SpPanedLayout newTopToBottom
		             positionOfSlider: 62 percent;
		             add: sourceEditor;
		             add: consoleText;
		             yourself.
	mainSplit := SpPanedLayout newLeftToRight
		             positionOfSlider: 45 percent;
		             add: leftSplit;
		             add: notebook;
		             yourself.
	^ SpBoxLayout newTopToBottom
		  spacing: 4;
		  add: toolbarRow1 height: rowHeight;
		  add: toolbarRow2 height: rowHeight;
		  add: mainSplit;
		  add: statusBar expand: false;
		  yourself
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> evaluateCurrentSource [

	| src res caughtError |
	src := (sourceEditor text ifNil: [ '' ]) asString.
	caughtError := nil.
	[
		res := self session evaluate: src.
		lastResult := res.
		self updateViewsFromEvalResult: res.
		statusBar label: (self formatStatusSummaryFor: res label: 'Evaluated') ]
		on: KaleidoscopeError , Error
		do: [ :ex | caughtError := ex ].
	caughtError ifNotNil: [ :ex |
		self
			handleActionError: ex
			consolePrefix: 'ERROR'
			statusPrefix: 'Error' ]
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> handleActionError: anException consolePrefix: consolePrefixString statusPrefix: statusPrefixString [

	| msg errLine |
	msg := anException messageText ifNil: [ '' ].
	errLine := consolePrefixString , ' [' , anException class name , ']: ' , msg.
	lastResult := nil.
	lastObjectBytes := nil.
	astTreeTable roots: #(  ).
	irPresenter text: ('; ' , errLine) asText.
	objectTabPresenter ifNotNil: [ :tab |
		tab summaryLabel label: statusPrefixString , ' (' , anException class name , ')'.
		tab summaryCode text: errLine ].
	symbolsTable items: self session symbolSummaryRows.
	consoleText text: errLine.
	statusBar label: statusPrefixString , ': ' , (anException messageText ifNil: [ anException class name ])
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> formatConsoleReportFor: anEvalResult [

	^ anEvalResult summaryReportWithPalette: self selectedPalette
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> formatMicroseconds: anInteger [

	| us |
	us := anInteger ifNil: [ 0 ].
	us >= 1000 ifTrue: [
		^ ((us / 1000.0) printShowingDecimalPlaces: 2) , ' ms' ].
	^ us printString , ' us'
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> formatStatusSummaryFor: anEvalResult label: actionLabel [

	^ actionLabel , ' on ' , anEvalResult backendUsed asString , ' (-O'
	  , anEvalResult optimizationLevel asString , ') in '
	  , (self formatMicroseconds:
			   anEvalResult compileMicroseconds + anEvalResult runMicroseconds)
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> fractalHeight [

	^ fractalHeight ifNil: [ 240 ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> fractalHeight: anInteger [

	fractalHeight := anInteger max: 1
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> fractalImagePresenter [

	^ fractalImagePresenter
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> fractalWidth [

	^ fractalWidth ifNil: [ 320 ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> fractalWidth: anInteger [

	fractalWidth := anInteger max: 1
]

{ #category : 'initialization' }
KaleidoscopeWorkbenchPresenter >> initializePresenters [

	| presets |
	presets := KaleidoscopeExamples allPresets.
	currentPreset := presets first.
	presetDropList := self newDropList
		                  items: presets;
		                  display: [ :p | p at: #title ];
		                  selectItem: currentPreset;
		                  yourself.
	backendDropList := self newDropList
		                   items: #( #auto #orc #interpreter );
		                   display: [ :b | b asString ];
		                   selectItem: self session backend;
		                   yourself.
	optLevelDropList := self newDropList
		                    items: #( 0 1 2 3 );
		                    display: [ :lvl | '-O' , lvl asString ];
		                    selectItem: self session optimizationLevel;
		                    yourself.
	debugCheckBox := self newCheckBox
		                 label: 'DWARF -g';
		                 state: self session debugInfo;
		                 yourself.
	paletteDropList := self newDropList
		                   items: KaleidoscopeMandelbrotRenderer availablePalettes;
		                   display: [ :pal | pal asString ];
		                   selectItem: #classicTwilight;
		                   yourself.
	objectTargetDropList := self newDropList
		                        items: KaleidoscopeObjectCompiler supportedTargets;
		                        display: [ :t | t asString ];
		                        selectItem: #host;
		                        yourself.
	evaluateButton := self newButton
		                  label: 'Evaluate';
		                  yourself.
	renderFractalButton := self newButton
		                       label: 'Render Fractal';
		                       yourself.
	compileObjectButton := self newButton
		                       label: 'Compile .o';
		                       yourself.
	resetSessionButton := self newButton
		                      label: 'Reset';
		                      yourself.

	sourceEditor := self newCode
		                withoutSyntaxHighlight;
		                withLineNumbers;
		                beNotWrapWord;
		                text: (currentPreset at: #source);
		                yourself.
	consoleText := self newCode
		               withoutSyntaxHighlight;
		               beNotEditable;
		               beNotWrapWord;
		               text: 'Ready. Click Evaluate or Render Fractal.';
		               yourself.

	irPresenter := LLVMIRTextStyler newIRCodePresenterOn: self.
	fractalImagePresenter := self newImage
		                         autoScale: true;
		                         yourself.
	astTreeTable := self class newASTTreeTableOn: self roots: #(  ).
	symbolsTable := self class
		                newSessionSymbolsTableOn: self
		                rows: self session symbolSummaryRows.
	objectTabPresenter := self instantiate: KaleidoscopeObjectTabPresenter.

	notebook := self newNotebook
		            addPageTitle: 'LLVM IR' provider: [ irPresenter ];
		            addPageTitle: 'Fractal Canvas' provider: [ fractalImagePresenter ];
		            addPageTitle: 'AST Tree' provider: [ astTreeTable ];
		            addPageTitle: 'Session Symbols' provider: [ symbolsTable ];
		            addPageTitle: 'Object & DWARF' provider: [ objectTabPresenter ];
		            yourself.
	statusBar := self newLabel
		             label: 'Kaleidoscope Session ready (' , self session effectiveBackend asString , ')';
		             yourself
]

{ #category : 'initialization' }
KaleidoscopeWorkbenchPresenter >> initializeWindow: aWindowPresenter [

	aWindowPresenter
		title: 'Kaleidoscope LLVM Workbench (Chapters 1–9)';
		initialExtent: 1220 @ 760;
		whenClosedDo: [
			self ownsSession ifTrue: [ self session dispose ] ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> irPresenter [

	^ irPresenter
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> lastResult [

	^ lastResult
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> loadPreset: aPresetDictionary [

	currentPreset := aPresetDictionary.
	sourceEditor text: (aPresetDictionary at: #source).
	(aPresetDictionary includesKey: #defaultPalette) ifTrue: [
		paletteDropList selectItem: (aPresetDictionary at: #defaultPalette) ].
	statusBar label: 'Loaded preset: ' , (aPresetDictionary at: #title)
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> notebook [

	^ notebook
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> optLevelDropList [

	^ optLevelDropList
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> paletteDropList [

	^ paletteDropList
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> presetDropList [

	^ presetDropList
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> renderCurrentFractal [

	| src evalRes kernelName renderer fractalRes caughtError |
	src := (sourceEditor text ifNil: [ '' ]) asString.
	caughtError := nil.
	[
		evalRes := self session evaluate: src.
		kernelName := self resolveFractalKernelName.
		renderer := KaleidoscopeMandelbrotRenderer new
			            session: self session;
			            kernelFunctionName: kernelName;
			            width: self fractalWidth;
			            height: self fractalHeight;
			            palette: self selectedPalette;
			            yourself.
		(currentPreset notNil and: [ (currentPreset at: #isFractal ifAbsent: [ false ]) == true ])
			ifTrue: [
				renderer
					xMin: (currentPreset at: #xMin);
					xMax: (currentPreset at: #xMax);
					yMin: (currentPreset at: #yMin);
					yMax: (currentPreset at: #yMax);
					maxIterations: (currentPreset at: #maxIterations) ].
		fractalRes := renderer renderEvalResult.
		fractalRes astNodes: evalRes astNodes.
		lastResult := fractalRes.
		self updateViewsFromEvalResult: fractalRes.
		notebook selectPageIndex: 2.
		statusBar label: (self formatStatusSummaryFor: fractalRes label: 'Rendered ' , kernelName) ]
		on: KaleidoscopeError , Error
		do: [ :ex | caughtError := ex ].
	caughtError ifNotNil: [ :ex |
		self
			handleActionError: ex
			consolePrefix: 'FRACTAL ERROR'
			statusPrefix: 'Fractal error' ]
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> compileCurrentObject [

	| compiler mod exportIR objBytes objError fmt hasDwarf sections exportedSyms report |
	lastObjectBytes := nil.
	[
		compiler := self newObjectCompilerForCurrentSource.
		mod := compiler compileToModule.
		exportIR := mod printIR.
		objError := nil.
		objBytes := [ compiler compileModuleToObjectBytes: mod ]
			            on: KaleidoscopeTargetUnavailableError
			            do: [ :ex |
				            objError := ex messageText.
				            nil ].
		lastObjectBytes := objBytes.
		exportedSyms := mod functions collect: [ :f | f name ].
		fmt := objBytes
			       ifNotNil: [ KaleidoscopeObjectCompiler detectObjectFormat: objBytes ]
			       ifNil: [ 'Offline Target IR (' , (objError ifNil: [ 'no binary backend' ]) , ')' ].
		hasDwarf := objBytes
			            ifNotNil: [ KaleidoscopeObjectCompiler objectHasDwarfDebugSections: objBytes ]
			            ifNil: [ compiler effectiveDebugInfo ].
		sections := objBytes
			            ifNotNil: [ KaleidoscopeObjectCompiler objectSectionNames: objBytes ]
			            ifNil: [ #(  ) ].
		report := String streamContents: [ :s |
			          s
				          nextPutAll: '=== Chapter 8–9 Relocatable Object (.o) & DWARF Report ==='; lf;
				          nextPutAll: 'Target Selector:  '; print: self selectedObjectTarget; lf;
				          nextPutAll: 'Target Triple:    '; nextPutAll: (mod targetTriple ifNil: [ '' ]); lf;
				          nextPutAll: 'Data Layout:      '; nextPutAll: (mod targetDataLayout ifNil: [ '' ]); lf;
				          nextPutAll: 'Opt Level:        -O'; print: compiler optimizationLevel; lf;
				          nextPutAll: 'Object Format:    '; nextPutAll: fmt; lf;
				          nextPutAll: 'Object Size:      ';
				          nextPutAll: (objBytes
						           ifNotNil: [ objBytes size asString , ' bytes' ]
						           ifNil: [ 'N/A (target IR ready)' ]); lf;
				          nextPutAll: 'DWARF Debug Info: ';
				          nextPutAll: (hasDwarf ifTrue: [ 'present' ] ifFalse: [ 'absent' ]); lf;
				          nextPutAll: 'Exported Symbols: ';
				          nextPutAll: (exportedSyms isEmpty
						           ifTrue: [ '(none)' ]
						           ifFalse: [ ', ' join: exportedSyms ]); lf.
			          sections isNotEmpty ifTrue: [
				          s
					          nextPutAll: 'Object Sections:  ';
					          nextPutAll: (', ' join: sections);
					          lf ].
			          s
				          lf;
				          nextPutAll: '--- Exported C-ABI LLVM IR ---'; lf;
				          nextPutAll: exportIR ].
		objectTabPresenter summaryCode text: report.
		objectTabPresenter summaryLabel label:
			fmt , ' (' , (mod targetTriple ifNil: [ '' ]) , ', '
			, (objBytes ifNotNil: [ objBytes size asString , ' B' ] ifNil: [ 'IR' ])
			, (hasDwarf ifTrue: [ ', DWARF -g' ] ifFalse: [ '' ]) , ')'.
		notebook selectPageIndex: 5.
		statusBar label:
			'Compiled Chapter 8 object for ' , (mod targetTriple ifNil: [ 'host' ])
			, (hasDwarf ifTrue: [ ' with DWARF -g' ] ifFalse: [ '' ]) ]
		on: KaleidoscopeError , Error
		do: [ :ex |
			self
				handleActionError: ex
				consolePrefix: 'OBJECT ERROR'
				statusPrefix: 'Object error' ]
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> exportCurrentObjectTo: aPathOrFileReference [

	| ref |
	lastObjectBytes := nil.
	ref := self newObjectCompilerForCurrentSource writeObjectFile: aPathOrFileReference.
	lastObjectBytes := ref binaryReadStreamDo: [ :s | s contents ].
	statusBar label: 'Exported ' , lastObjectBytes size asString , ' bytes to ' , ref fullName.
	^ ref
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> exportCurrentObjectToDefaultPath [

	| defaultRef |
	defaultRef := FileLocator temp / 'kaleidoscope_export.o'.
	^ [ self exportCurrentObjectTo: defaultRef ]
		  on: KaleidoscopeError , Error
		  do: [ :ex |
			  self
				  handleActionError: ex
				  consolePrefix: 'EXPORT ERROR'
				  statusPrefix: 'Export error'.
			  nil ]
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> newObjectCompilerForCurrentSource [

	^ KaleidoscopeObjectCompiler new
		  session: self session;
		  source: (sourceEditor text ifNil: [ '' ]) asString;
		  target: self selectedObjectTarget;
		  optimizationLevel: self session optimizationLevel;
		  debugInfo: self session debugInfo;
		  sourceFilename: self session sourceFilename;
		  sourceDirectory: self session sourceDirectory;
		  yourself
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> objectSummaryPresenter [

	^ objectTabPresenter summaryCode
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> objectTabPresenter [

	^ objectTabPresenter
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> objectTargetDropList [

	^ objectTargetDropList
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> selectObjectTarget: aTargetSymbol [

	objectTargetDropList selectItem: aTargetSymbol
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> selectedObjectTarget [

	^ objectTargetDropList selectedItem ifNil: [ #host ]
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> resetSession [

	self session reset.
	lastResult := nil.
	lastObjectBytes := nil.
	symbolsTable items: #(  ).
	astTreeTable roots: #(  ).
	irPresenter text: '' asText.
	objectTabPresenter ifNotNil: [ :tab |
		tab summaryLabel label: 'Chapter 8–9 Relocatable Object (.o) & DWARF Inspector'.
		tab summaryCode text: 'Session reset.' ].
	consoleText text: 'Session reset.'.
	statusBar label: 'Session reset.'
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> isValidFractalKernelNode: aFunctionNode [

	^ aFunctionNode notNil and: [
		  aFunctionNode prototype isNormal and: [
			  aFunctionNode prototype arity = 2 ] ]
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> resolveFractalKernelName [

	| defs |
	defs := self session definitions.
	(currentPreset notNil and: [ currentPreset includesKey: #kernel ]) ifTrue: [
		| presetKernel |
		presetKernel := currentPreset at: #kernel.
		(self isValidFractalKernelNode: (defs at: presetKernel ifAbsent: [ nil ]))
			ifTrue: [ ^ presetKernel ] ].
	#( 'mandelconverge' 'juliaconverge' ) do: [ :candidate |
		(self isValidFractalKernelNode: (defs at: candidate ifAbsent: [ nil ]))
			ifTrue: [ ^ candidate ] ].
	(defs keys sorted) do: [ :fnName |
		(self isValidFractalKernelNode: (defs at: fnName)) ifTrue: [
			^ fnName ] ].
	KaleidoscopeCodegenError
		signal: 'Define a 2-argument fractal kernel function (e.g. def mandelconverge(real imag) ...) first'
		at: nil
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> selectBackend: aBackendSymbol [

	backendDropList selectItem: aBackendSymbol.
	self session backend: aBackendSymbol
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> selectOptimizationLevel: anInteger [

	optLevelDropList selectItem: anInteger.
	self session optimizationLevel: anInteger
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> selectPalette: aPaletteSymbol [

	paletteDropList selectItem: aPaletteSymbol
]

{ #category : 'actions' }
KaleidoscopeWorkbenchPresenter >> selectPresetById: aPresetIdSymbol [

	| preset |
	preset := KaleidoscopeExamples presetWithId: aPresetIdSymbol.
	presetDropList selectItem: preset.
	self loadPreset: preset
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> selectedPalette [

	^ paletteDropList selectedItem ifNil: [ #classicTwilight ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> ownsSession [

	session ifNil: [ self session ].
	^ ownsSession == true
]

{ #category : 'initialization' }
KaleidoscopeWorkbenchPresenter >> setModelBeforeInitialization: aKaleidoscopeSession [

	session := aKaleidoscopeSession.
	ownsSession := false
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> session [

	^ session ifNil: [
		  ownsSession := true.
		  session := KaleidoscopeSession new
			             optimizationLevel: 2;
			             yourself ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> session: aKaleidoscopeSession [

	(ownsSession == true and: [
		 session notNil and: [ session ~~ aKaleidoscopeSession ] ]) ifTrue: [
		[ session dispose ] on: Error do: [ :ignore | ] ].
	session := aKaleidoscopeSession.
	ownsSession := false.
	self syncPresentersFromSession
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> syncPresentersFromSession [

	session ifNil: [ ^ self ].
	backendDropList ifNotNil: [ backendDropList selectItem: session backend ].
	optLevelDropList ifNotNil: [ optLevelDropList selectItem: session optimizationLevel ].
	debugCheckBox ifNotNil: [ debugCheckBox state: session debugInfo ].
	symbolsTable ifNotNil: [ symbolsTable items: session symbolSummaryRows ].
	statusBar ifNotNil: [
		statusBar label:
			'Kaleidoscope Session ready (' , session effectiveBackend asString , ')' ]
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> sourceEditor [

	^ sourceEditor
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> statusBar [

	^ statusBar
]

{ #category : 'accessing' }
KaleidoscopeWorkbenchPresenter >> symbolsTable [

	^ symbolsTable
]

{ #category : 'private' }
KaleidoscopeWorkbenchPresenter >> updateViewsFromEvalResult: anEvalResult [

	irPresenter text: (LLVMIRTextStyler style: anEvalResult irString).
	consoleText text: (self formatConsoleReportFor: anEvalResult).
	astTreeTable roots: anEvalResult astNodes.
	symbolsTable items: self session symbolSummaryRows.
	anEvalResult renderedForm ifNotNil: [ :form |
		fractalImagePresenter image: form ]
]
