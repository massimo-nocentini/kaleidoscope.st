Class {
	#name : 'KaleidoscopeMandelbrotTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testRendersOfficialChapter6AsciiAndRowTiledNativeMandelbrotWithInterpreterParity [

	| mandelDefs asciiScript interpSession interpAscii interpRenderer interpGrid engine unitsBefore orcSession orcAscii orcRenderer orcGrid trapSession trapRenderer |
	mandelDefs :=
		'extern putchard(char);' , String lf
		, 'def unary!(v) if v then 0 else 1;' , String lf
		, 'def binary> 10 (LHS RHS) RHS < LHS;' , String lf
		, 'def binary| 5 (LHS RHS) if LHS then 1 else if RHS then 1 else 0;' , String lf
		, 'def binary& 6 (LHS RHS) if !LHS then 0 else !!RHS;' , String lf
		, 'def binary : 1 (x y) y;' , String lf
		, 'def printdensity(d) if d > 8 then putchard(32) else if d > 4 then putchard(46) else if d > 2 then putchard(43) else putchard(42);' , String lf
		, 'def mandelconverger(real imag iters creal cimag) if iters > 255 | (real*real + imag*imag > 4) then iters else mandelconverger(real*real - imag*imag + creal, 2*real*imag + cimag, iters+1, creal, cimag);' , String lf
		, 'def mandelconverge(real imag) mandelconverger(real, imag, 0, real, imag);' , String lf
		, 'def mandelhelp(xmin xmax xstep ymin ymax ystep) for y = ymin, y < ymax, ystep in ((for x = xmin, x < xmax, xstep in printdensity(mandelconverge(x,y))) : putchard(10));' , String lf
		, 'def mandel(realstart imagstart realmag imagmag) mandelhelp(realstart, realstart+realmag*24, realmag, imagstart, imagstart+imagmag*12, imagmag);'.
	asciiScript := mandelDefs , String lf , 'mandel(-2.3, -1.2, 0.15, 0.2)'.

	interpSession := KaleidoscopeSession new backend: #interpreter; yourself.
	interpAscii := interpSession evaluate: asciiScript.
	self assert: (interpAscii output includesSubstring: '*').
	self assert: (interpAscii output includesSubstring: '+').

	interpRenderer := KaleidoscopeMandelbrotRenderer new
		                  session: interpSession;
		                  kernelFunctionName: 'mandelconverge';
		                  width: 20;
		                  height: 11;
		                  rowsPerTile: 4;
		                  xMin: -2.1;
		                  xMax: 0.7;
		                  yMin: -1.2;
		                  yMax: 1.2;
		                  yourself.
	interpGrid := interpRenderer renderFloatGrid.
	self assert: interpGrid size equals: 220.

	#( #classicTwilight #monochromeInk #inferno #ocean ) do: [ :pal |
		| form |
		interpRenderer palette: pal.
		form := interpRenderer renderForm.
		self assert: form width equals: 20.
		self assert: form height equals: 11.
		self assert: form depth equals: 32 ].

	engine := LLVMOrcEngine default.
	unitsBefore := engine isAvailable
		               ifTrue: [ engine activeUnits size ]
		               ifFalse: [ 0 ].
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		orcSession := KaleidoscopeSession new
			              backend: #orc;
			              optimizationLevel: 3;
			              yourself.
		orcAscii := orcSession evaluate: asciiScript.
		self assert: orcAscii output equals: interpAscii output.

		orcRenderer := KaleidoscopeMandelbrotRenderer new
			               session: orcSession;
			               kernelFunctionName: 'mandelconverge';
			               width: 20;
			               height: 11;
			               rowsPerTile: 4;
			               xMin: -2.1;
			               xMax: 0.7;
			               yMin: -1.2;
			               yMax: 1.2;
			               palette: #inferno;
			               yourself.
		orcGrid := orcRenderer renderFloatGrid.
		self assert: orcGrid equals: interpGrid.
		self assert: orcRenderer renderForm bits equals: (interpRenderer palette: #inferno; renderForm) bits.
		self assert: engine activeUnits size equals: unitsBefore ].

	"C2: trap inside tiled kernel raises KaleidoscopeExecutionLimitError cleanly and retires tile unit"
	trapSession := KaleidoscopeSession new
		               maxCallDepth: 16;
		               yourself.
	trapSession evaluate: 'def runaway2(x y) runaway2(x + 1, y) + 1'.
	trapRenderer := KaleidoscopeMandelbrotRenderer new
		                session: trapSession;
		                kernelFunctionName: 'runaway2';
		                width: 8;
		                height: 6;
		                rowsPerTile: 2;
		                yourself.
	self should: [ trapRenderer renderFloatGrid ] raise: KaleidoscopeExecutionLimitError.
	engine isAvailable ifTrue: [
		self assert: engine activeUnits size equals: unitsBefore ]
]

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testBinaryRecursionBombLatencyPerPixelLoopBudgetAndMidTileTraps [

	| backends engine unitsBefore juliaSource interpGrid |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	engine := LLVMOrcEngine default.
	unitsBefore := engine isAvailable
		               ifTrue: [ engine activeUnits size ]
		               ifFalse: [ 0 ].

	"C2: Exponential binary recursion bomb at maxCallDepth=64 must abort in < 50 ms on both backends"
	backends do: [ :be |
		#( 0 3 ) do: [ :opt |
			| s t0 t1 bombErr bombLoopErr |
			s := KaleidoscopeSession new
				     backend: be;
				     optimizationLevel: opt;
				     maxCallDepth: 64;
				     yourself.
			s evaluate: 'def bomb(x) bomb(x + 1) + bomb(x + 2)'.
			t0 := Time microsecondClockValue.
			bombErr := nil.
			[ s evaluate: 'bomb(1)' ]
				on: KaleidoscopeExecutionLimitError
				do: [ :ex | bombErr := ex ].
			t1 := Time microsecondClockValue.
			self assert: bombErr notNil.
			self assert: bombErr limitKind equals: #callDepth.
			self assert: bombErr limit equals: 64.
			self assert: t1 - t0 < 50000.

			s evaluate: 'def bomb_loop(x) bomb_loop(x + 1) + (for i = 0, 1, 1 in 0)'.
			bombLoopErr := nil.
			[ s evaluate: 'bomb_loop(1)' ]
				on: KaleidoscopeExecutionLimitError
				do: [ :ex | bombLoopErr := ex ].
			self assert: bombLoopErr notNil.
			self assert: bombLoopErr limitKind equals: #callDepth ] ].

	"Per-pixel step budget: 221-iteration Julia kernel (~1107 unified call+loop steps per interior pixel) must succeed at maxLoopSteps=1500 across multi-pixel tiles"
	juliaSource := (KaleidoscopeExamples presetWithId: #ch7_julia_fractal) at: #source.
	interpGrid := nil.
	backends do: [ :be |
		| s rnd grid midLoopErr midBombErr okGrid |
		s := KaleidoscopeSession new
			     backend: be;
			     optimizationLevel: 3;
			     maxCallDepth: 64;
			     maxLoopSteps: 1500;
			     yourself.
		s evaluate: juliaSource.
		rnd := KaleidoscopeMandelbrotRenderer new
			       session: s;
			       kernelFunctionName: 'juliaconverge';
			       width: 16;
			       height: 12;
			       rowsPerTile: 6;
			       xMin: -1.6;
			       xMax: 1.6;
			       yMin: -1.1;
			       yMax: 1.1;
			       yourself.
		grid := rnd renderFloatGrid.
		self assert: grid size equals: 192.
		interpGrid
			ifNil: [ interpGrid := grid ]
			ifNotNil: [ self assert: grid equals: interpGrid ].

		"Mid-tile #loopBudget trap (triggered only when x > 0.0) and #callDepth binary bomb trap"
		s evaluate:
			'def mid_loop_trap(x y) if x > 0.0 then (for i = 0, 1, 1 in 0) else 5.0;' , String lf
			, 'def mid_bomb_trap(x y) if x > 0.0 then mid_bomb_trap(x + 1, y) + mid_bomb_trap(x + 2, y) else 5.0'.

		rnd kernelFunctionName: 'mid_loop_trap'.
		midLoopErr := nil.
		[ rnd renderFloatGrid ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | midLoopErr := ex ].
		self assert: midLoopErr notNil.
		self assert: midLoopErr limitKind equals: #loopBudget.
		self assert: midLoopErr limit equals: 1500.

		rnd kernelFunctionName: 'mid_bomb_trap'.
		midBombErr := nil.
		[ rnd renderFloatGrid ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | midBombErr := ex ].
		self assert: midBombErr notNil.
		self assert: midBombErr limitKind equals: #callDepth.
		self assert: midBombErr limit equals: 64.

		"Renderer and session recover cleanly after mid-tile traps with zero leaked ORC units"
		rnd kernelFunctionName: 'juliaconverge'.
		okGrid := rnd renderFloatGrid.
		self assert: okGrid equals: interpGrid.
		engine isAvailable ifTrue: [
			self assert: engine activeUnits size equals: unitsBefore ] ]
]

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testCompiledEvalAndTilePrimitivesRejectReadOnlyByteArrayAndSymbolOutputBuffers [

	| engine s evalIR ioIR renderer tileMod tileIR evalUnit ioUnit tileUnit roHdr roOut mutParams sym64 |
	LLVMOrcEngine isAvailable ifFalse: [ ^ self ].
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self skip ].
	engine := LLVMOrcEngine default.

	s := KaleidoscopeSession new backend: #orc; yourself.
	evalIR := (s evaluate: '42.5') executionIRString.
	ioIR := (s evaluate: 'extern putchard(c); putchard(65)') executionIRString.
	s evaluate: 'def k2(x y) x + y'.
	renderer := KaleidoscopeMandelbrotRenderer new
		            session: s;
		            kernelFunctionName: 'k2';
		            width: 2;
		            height: 2;
		            rowsPerTile: 2;
		            yourself.
	tileMod := renderer
		           buildTilePrimitiveModuleForDefinitions: s definitions
		           externals: s externals
		           customSymbols: s customExternalSymbols.
	tileIR := tileMod printIR.

	roHdr := (ByteArray new: 64 withAll: 7)
		         beReadOnlyObject;
		         yourself.
	roOut := (ByteArray new: 64 withAll: 9)
		         beReadOnlyObject;
		         yourself.
	mutParams := ByteArray new: 64.
	mutParams
		unsignedLongLongAt: 33 put: 2;
		unsignedLongLongAt: 41 put: 2.
	sym64 := (String new: 64 withAll: $Q) asSymbol.

	evalUnit := engine
		            compilePrimitiveIR: evalIR
		            symbol: '__kal_prim_entry'
		            name: 'kal_m3_eval_ro_test'
		            optLevel: 1.
	ioUnit := engine
		          compilePrimitiveIR: ioIR
		          symbol: '__kal_prim_entry'
		          name: 'kal_m3_io_ro_test'
		          optLevel: 1.
	tileUnit := engine
		            compilePrimitiveIR: tileIR
		            symbol: '__kal_grid_tile_prim'
		            name: 'kal_m3_tile_ro_test'
		            optLevel: 1.
	[
		self should: [ engine invokePrimitiveUnit: evalUnit with: roHdr ] raise: LLVMOrcError.
		self should: [ engine invokePrimitiveUnit: evalUnit with: sym64 ] raise: LLVMOrcError.

		self
			should: [
				engine
					invokePrimitiveUnit: ioUnit
					with: (ByteArray new: 64)
					with: roHdr
					with: (ByteArray new: 65536 * 8) ]
			raise: LLVMOrcError.
		self
			should: [
				engine
					invokePrimitiveUnit: ioUnit
					with: sym64
					with: (ByteArray new: 65536)
					with: (ByteArray new: 65536 * 8) ]
			raise: LLVMOrcError.

		self
			should: [ engine invokePrimitiveUnit: tileUnit with: mutParams with: roOut ]
			raise: LLVMOrcError.
		self
			should: [ engine invokePrimitiveUnit: tileUnit with: mutParams with: sym64 ]
			raise: LLVMOrcError.
		self
			should: [
				| roParams |
				roParams := mutParams copy
					            beReadOnlyObject;
					            yourself.
				engine invokePrimitiveUnit: tileUnit with: roParams with: (ByteArray new: 64) ]
			raise: LLVMOrcError.

		self assert: roHdr equals: (ByteArray new: 64 withAll: 7).
		self assert: roOut equals: (ByteArray new: 64 withAll: 9).
		self assert: sym64 asString equals: (String new: 64 withAll: $Q) ]
		ensure: [
			[ engine retireCodeUnit: evalUnit ] on: Error do: [ :ignore | ].
			[ engine retireCodeUnit: ioUnit ] on: Error do: [ :ignore | ].
			[ engine retireCodeUnit: tileUnit ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testRendererValidatesDimensionsIdenticallyAcrossOrcAndInterpreter [

	| backends wideInterp |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	wideInterp := nil.
	backends do: [ :be |
		| s renderer wideGrid |
		s := KaleidoscopeSession new backend: be; yourself.
		s evaluate: 'def flat_k(x y) x + y'.
		renderer := KaleidoscopeMandelbrotRenderer new
			            session: s;
			            kernelFunctionName: 'flat_k';
			            yourself.

		#( 0 -5 16385 70000 ) do: [ :badDim |
			self should: [ renderer width: badDim; renderFloatGrid ] raise: KaleidoscopeCodegenError.
			renderer width: 8.
			self should: [ renderer height: badDim; renderFloatGrid ] raise: KaleidoscopeCodegenError.
			renderer height: 8.
			self should: [ renderer rowsPerTile: badDim; renderFloatGrid ] raise: KaleidoscopeCodegenError.
			renderer rowsPerTile: 4 ].

		"Boundary width = 16384, height = 1 must succeed identically on both #interpreter and #orc"
		renderer
			width: 16384;
			height: 1;
			rowsPerTile: 16.
		wideGrid := renderer renderFloatGrid.
		self assert: wideGrid size equals: 16384.
		wideInterp
			ifNil: [ wideInterp := wideGrid ]
			ifNotNil: [ self assert: wideGrid equals: wideInterp ] ]
]

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testTilePrimitiveRejectsCraftedIntegerOverflowParametersBeforeMultiplication [

	| engine s renderer tileMod unit outBuf |
	LLVMOrcEngine isAvailable ifFalse: [ ^ self ].
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self skip ].
	engine := LLVMOrcEngine default.

	s := KaleidoscopeSession new backend: #orc; yourself.
	s evaluate: 'def k2(x y) x + y'.
	renderer := KaleidoscopeMandelbrotRenderer new
		            session: s;
		            kernelFunctionName: 'k2';
		            width: 4;
		            height: 4;
		            rowsPerTile: 4;
		            yourself.
	tileMod := renderer
		           buildTilePrimitiveModuleForDefinitions: s definitions
		           externals: s externals
		           customSymbols: s customExternalSymbols.
	unit := engine
		        compilePrimitiveIR: tileMod printIR
		        symbol: '__kal_grid_tile_prim'
		        name: 'kal_m4_overflow_test'
		        optLevel: 2.
	outBuf := ByteArray new: 64.
	[
		{
			{ 1 bitShift: 32. 1 bitShift: 32 }.
			{ 16385. 1 }.
			{ 1. 16385 }.
			{ 256. 512 }.
			{ 0. 4 }.
			{ 4. 0 } } do: [ :pair |
			| craftedParams |
			craftedParams := ByteArray new: 64.
			craftedParams
				unsignedLongLongAt: 33 put: pair first;
				unsignedLongLongAt: 41 put: pair second.
			self
				should: [ engine invokePrimitiveUnit: unit with: craftedParams with: outBuf ]
				raise: LLVMOrcError ] ]
		ensure: [ [ engine retireCodeUnit: unit ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testRendererDefaultsToO3OptimizationLevelAndSupportsExplicitOverride [

	| s renderer resDefault resO1 |
	s := KaleidoscopeSession new.
	self assert: s optimizationLevel equals: 2.
	s evaluate: 'def k2(x y) x * x + y * y'.

	renderer := KaleidoscopeMandelbrotRenderer new
		            session: s;
		            kernelFunctionName: 'k2';
		            width: 4;
		            height: 3;
		            yourself.
	self assert: renderer optimizationLevel equals: 3.
	resDefault := renderer renderEvalResult.
	self assert: resDefault optimizationLevel equals: 3.

	renderer optimizationLevel: 1.
	self assert: renderer optimizationLevel equals: 1.
	resO1 := renderer renderEvalResult.
	self assert: resO1 optimizationLevel equals: 1.
	self assert: resO1 renderedForm extent equals: 4 @ 3.

	self should: [ renderer optimizationLevel: -1 ] raise: Error.
	self should: [ renderer optimizationLevel: 4 ] raise: Error
]

{ #category : 'tests' }
KaleidoscopeMandelbrotTest >> testRendersHighResolution1920x1080SeahorseZoomAnd3840WideFractalPresetsWithDynamicTileScaling [

	| probe slowSession slowRenderer lowCapErr |
	probe := KaleidoscopeMandelbrotRenderer new.
	probe width: 1920; height: 1080.
	self assert: probe effectiveRowsPerTile equals: 2.
	self assert: probe maxTileSteps equals: 3840 * 65536.

	probe width: 3840; height: 2160.
	self assert: probe effectiveRowsPerTile equals: 1.
	self assert: probe maxTileSteps equals: 3840 * 65536.

	probe width: 16384; height: 1.
	self assert: probe effectiveRowsPerTile equals: 1.
	self assert: probe maxTileSteps equals: 16384 * 65536.

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		| seahorse seahorseSession fullHdRenderer fullHdGrid |
		seahorse := KaleidoscopeExamples presetWithId: #ch6_seahorse_zoom.
		seahorseSession := KaleidoscopeSession new
			                   backend: #orc;
			                   optimizationLevel: 3;
			                   yourself.
		[
			seahorseSession evaluate: (seahorse at: #source).
			fullHdRenderer := KaleidoscopeMandelbrotRenderer new
				                  session: seahorseSession;
				                  kernelFunctionName: (seahorse at: #kernel);
				                  xMin: (seahorse at: #xMin);
				                  xMax: (seahorse at: #xMax);
				                  yMin: (seahorse at: #yMin);
				                  yMax: (seahorse at: #yMax);
				                  maxIterations: (seahorse at: #maxIterations);
				                  width: 1920;
				                  height: 1080;
				                  yourself.
			fullHdGrid := fullHdRenderer renderFloatGrid.
			self assert: fullHdGrid size equals: 1920 * 1080 ]
			ensure: [ seahorseSession dispose ].

		#( #ch6_native_mandelbrot #ch6_seahorse_zoom #ch7_julia_fractal ) do: [ :presetId |
			| preset s r stripGrid |
			preset := KaleidoscopeExamples presetWithId: presetId.
			s := KaleidoscopeSession new
				     backend: #orc;
				     optimizationLevel: 3;
				     yourself.
			[
				s evaluate: (preset at: #source).
				r := KaleidoscopeMandelbrotRenderer new
					     session: s;
					     kernelFunctionName: (preset at: #kernel);
					     xMin: (preset at: #xMin);
					     xMax: (preset at: #xMax);
					     yMin: (preset at: #yMin);
					     yMax: (preset at: #yMax);
					     maxIterations: (preset at: #maxIterations);
					     width: 3840;
					     height: 16;
					     yourself.
				stripGrid := r renderFloatGrid.
				self assert: stripGrid size equals: 3840 * 16 ]
				ensure: [ s dispose ] ] ].

	"Explicitly low maxTileSteps: 20000 must still abort slow tiles cleanly"
	slowSession := KaleidoscopeSession new.
	[
		slowSession evaluate: 'def dense_tile_k(x y) (for i = 1, i < 1200, 1 in 0) + x + y'.
		slowRenderer := KaleidoscopeMandelbrotRenderer new
			                session: slowSession;
			                kernelFunctionName: 'dense_tile_k';
			                width: 32;
			                height: 4;
			                rowsPerTile: 4;
			                maxTileSteps: 20000;
			                yourself.
		self assert: slowRenderer maxTileSteps equals: 20000.
		lowCapErr := nil.
		[ slowRenderer renderFloatGrid ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | lowCapErr := ex ].
		self assert: lowCapErr notNil.
		self assert: lowCapErr limitKind equals: #loopBudget.
		self assert: lowCapErr limit equals: 20000 ]
		ensure: [ slowSession dispose ]
]

