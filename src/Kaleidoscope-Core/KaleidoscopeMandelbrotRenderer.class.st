"
I render any 2-argument Kaleidoscope fractal/field kernel `(x, y) -> double` (such as Chapter 6 `mandelconverge(real, imag)` or Chapter 7 mutable-`var` Julia kernels) over a 2D coordinate grid in bounded row tiles (`rowsPerTile`, default `16`).

On `#orc`, I compile a single reusable `-O3` native tile primitive unit (`@__kal_grid_tile_prim`), check recursion/loop traps after every tile (`C2`), yield between tiles so the Pharo UI stays responsive, and retire the compiled unit deterministically in `ensure:`. On non-ORC VMs (`#interpreter`), I fall back automatically to `KaleidoscopeInterpreter` with identical coordinate math and palette mapping.
"
Class {
	#name : 'KaleidoscopeMandelbrotRenderer',
	#superclass : 'Object',
	#instVars : [
		'session',
		'kernelFunctionName',
		'xMin',
		'xMax',
		'yMin',
		'yMax',
		'width',
		'height',
		'rowsPerTile',
		'maxIterations',
		'maxTileSteps',
		'optimizationLevel',
		'palette',
		'lastCompileMicroseconds',
		'lastRunMicroseconds',
		'lastIRString'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'constants' }
KaleidoscopeMandelbrotRenderer class >> availablePalettes [

	^ #( #classicTwilight #inferno #ocean #monochromeInk )
]

{ #category : 'palettes' }
KaleidoscopeMandelbrotRenderer class >> colorWordForValue: rawFloat maxIterations: maxIter palette: paletteSymbol [

	| v t r g b |
	(rawFloat isNaN or: [ rawFloat isInfinite ])
		ifTrue: [ v := 0.0 ]
		ifFalse: [ v := (rawFloat max: 0.0) min: maxIter asFloat ].
	v >= (maxIter asFloat - 0.5) ifTrue: [
		^ paletteSymbol == #monochromeInk
			  ifTrue: [ 16rFF141820 ]
			  ifFalse: [ 16rFF070810 ] ].
	t := (v / (maxIter asFloat max: 1.0)) sqrt.
	paletteSymbol == #monochromeInk ifTrue: [
		| lum |
		lum := (245.0 - (t * 215.0)) rounded min: 255 max: 0.
		^ self packARGBRed: lum green: lum blue: (lum + 6 min: 255) ].
	paletteSymbol == #inferno ifTrue: [
		r := (t * 360.0) rounded min: 255 max: 12.
		g := ((t * t) * 235.0) rounded min: 255 max: 4.
		b := (((1.0 - ((t - 0.35) abs * 2.1)) max: 0.0) * 185.0) rounded min: 255 max: 16.
		^ self packARGBRed: r green: g blue: b ].
	paletteSymbol == #ocean ifTrue: [
		r := ((t * t * t) * 210.0) rounded min: 255 max: 6.
		g := ((t sqrt) * 215.0) rounded min: 255 max: 24.
		b := (75.0 + (t * 180.0)) rounded min: 255 max: 48.
		^ self packARGBRed: r green: g blue: b ].
	"Default #classicTwilight: deep indigo -> cobalt -> warm gold -> ivory"
	r := ((t * t) * 255.0 + (t * 40.0)) rounded min: 255 max: 14.
	g := ((t * t) * 225.0 + (t * 25.0)) rounded min: 255 max: 18.
	b := (55.0 + ((1.0 - (t * 0.65)) * 195.0)) rounded min: 255 max: 35.
	^ self packARGBRed: r green: g blue: b
]

{ #category : 'constants' }
KaleidoscopeMandelbrotRenderer class >> maxDimension [

	^ 16384
]

{ #category : 'constants' }
KaleidoscopeMandelbrotRenderer class >> maxTilePixels [

	^ 65536
]

{ #category : 'palettes' }
KaleidoscopeMandelbrotRenderer class >> packARGBRed: r green: g blue: b [

	^ ((16rFF bitShift: 24) bitOr: ((r bitAnd: 16rFF) bitShift: 16))
		  bitOr: (((g bitAnd: 16rFF) bitShift: 8) bitOr: (b bitAnd: 16rFF))
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> buildTilePrimitiveModuleForDefinitions: defsDict externals: extsDict customSymbols: customSyms [

	| cg mod maxPix fn entryBlk readBlk writeOutBlk failBlk b pLenSlot argc pOop1 pPtr1 pNull1 pLen1 params totPix |
	cg := KaleidoscopeCodegen new
		      definitions: defsDict;
		      externals: extsDict;
		      customExternalSymbols: customSyms;
		      captureStandardIO: true;
		      enableRuntimeGuards: true;
		      maxCallDepth: session maxCallDepth;
		      maxLoopSteps: session maxLoopSteps;
		      maxStackBytes: session maxStackBytes;
		      maxTileSteps: self maxTileSteps;
		      reachableOnly: true;
		      rootFunctionNames: { kernelFunctionName };
		      functionLinkage: 'internal';
		      debugInfo: session debugInfo;
		      sourceFilename: session sourceFilename;
		      sourceDirectory: session sourceDirectory;
		      isOptimized: self optimizationLevel > 0;
		      yourself.
	(cg usesCapturedStandardIOForNodes: #(  )) ifTrue: [
		cg prepopulateHook: [ :m :gen |
			KaleidoscopeOrcJIT new defineIOCaptureRuntimeInModule: m capacity: 0 ] ].
	mod := cg emitModuleForNodes: #(  ).
	maxPix := self class maxTilePixels.
	mod addRawGlobalLine:
		'@__kal_tile_buf = internal global [' , maxPix asString , ' x double] zeroinitializer, align 16'.
	KaleidoscopeOrcJIT new declarePrimitiveRuntimeHelpersOn: mod.

	fn := mod
		      defineFunction: '__kal_grid_tile_prim'
		      returnType: LLVMType void
		      paramTypes: #(  )
		      paramNames: #(  ).
	entryBlk := fn appendBlock: 'entry'.
	readBlk := fn appendBlock: 'read.params'.
	writeOutBlk := fn appendBlock: 'write.out'.
	failBlk := fn appendBlock: 'fail'.

	b := LLVMIRBuilder new positionAtEnd: entryBlk; yourself.
	pLenSlot := b entryAlloca: LLVMType i64 name: 'plen' align: 8.
	argc := b call: 'llvmir_prim_arg_count' returnType: LLVMType i64 args: #(  ).
	b condBr: (b icmp: #eq lhs: argc rhs: (LLVMValue i64: 3)) then: readBlk else: failBlk.

	"Phase 1: read scalar parameters into SSA registers before any Kaleidoscope/extern call (M3)"
	b positionAtEnd: readBlk.
	pOop1 := b call: 'llvmir_prim_stack_value' returnType: LLVMType i64 args: { (LLVMValue i64: 1) }.
	b store: (LLVMValue i64: 0) to: pLenSlot align: 8.
	pPtr1 := b call: 'llvmir_prim_writable_bytes_data' returnType: LLVMType ptr args: { pOop1. pLenSlot }.
	pNull1 := b icmp: #eq lhs: pPtr1 rhs: LLVMValue nullPtr.
	pLen1 := b load: LLVMType i64 from: pLenSlot align: 8.
	b
		condBr: (b or: pNull1 and: (b icmp: #slt lhs: pLen1 rhs: (LLVMValue i64: 64)))
		then: failBlk
		else: (fn appendBlock: 'check.dims').

	b positionAtEnd: fn blocks last.
	params := self loadTileParametersFrom: pPtr1 withBuilder: b.
	totPix := self
		          emitTileDimensionGuardFor: params
		          maxPixels: maxPix
		          function: fn
		          failBlock: failBlk
		          builder: b.
	self
		emitTileKernelLoopFor: params
		function: fn
		writeOutBlock: writeOutBlk
		builder: b.
	self
		emitTileOutputCopyTotalPixels: totPix
		pLenSlot: pLenSlot
		function: fn
		writeOutBlock: writeOutBlk
		failBlock: failBlk
		builder: b.

	b positionAtEnd: failBlk.
	b call: 'llvmir_prim_fail_for' returnType: LLVMType void args: { (LLVMValue i64: 3) }.
	b retVoid.
	^ mod
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> emitTileDimensionGuardFor: params maxPixels: maxPix function: fn failBlock: failBlk builder: b [

	| maxDim wVal rowsVal rowStartVal badW badRows badStart badBounds mulBlk initBlk totPix |
	maxDim := self class maxDimension.
	wVal := params at: 5.
	rowsVal := params at: 6.
	rowStartVal := params at: 7.
	badW := b
		        or: (b icmp: #slt lhs: wVal rhs: (LLVMValue i64: 1))
		        and: (b icmp: #sgt lhs: wVal rhs: (LLVMValue i64: maxDim)).
	badRows := b
		           or: (b icmp: #slt lhs: rowsVal rhs: (LLVMValue i64: 1))
		           and: (b icmp: #sgt lhs: rowsVal rhs: (LLVMValue i64: maxDim)).
	badStart := b icmp: #slt lhs: rowStartVal rhs: (LLVMValue i64: 0).
	badBounds := b or: (b or: badW and: badRows) and: badStart.
	mulBlk := fn appendBlock: 'tile.mul'.
	initBlk := fn appendBlock: 'tile.init'.
	b condBr: badBounds then: failBlk else: mulBlk.

	b positionAtEnd: mulBlk.
	totPix := b binaryOp: 'mul' lhs: wVal rhs: rowsVal name: 'totpix'.
	b
		condBr: (b icmp: #ugt lhs: totPix rhs: (LLVMValue i64: maxPix))
		then: failBlk
		else: initBlk.
	b positionAtEnd: initBlk.
	^ totPix
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> emitTileKernelLoopFor: params function: fn writeOutBlock: writeOutBlk builder: b [

	| rSlot cSlot rowCondBlk rowBodyBlk colCondBlk colBodyBlk rowIncBlk rVal trap32 rowIdx yVal cVal xVal kVal flatIdx tileDst |
	rSlot := b entryAlloca: LLVMType i64 name: 'r' align: 8.
	cSlot := b entryAlloca: LLVMType i64 name: 'c' align: 8.
	rowCondBlk := fn appendBlock: 'row.cond'.
	rowBodyBlk := fn appendBlock: 'row.body'.
	colCondBlk := fn appendBlock: 'col.cond'.
	colBodyBlk := fn appendBlock: 'col.body'.
	rowIncBlk := fn appendBlock: 'row.inc'.

	KaleidoscopeOrcJIT new emitResetExecutionGuardsWithBuilder: b.
	b store: (LLVMValue i64: 0) to: rSlot align: 8.
	b br: rowCondBlk.

	b positionAtEnd: rowCondBlk.
	rVal := b load: LLVMType i64 from: rSlot align: 8.
	trap32 := b load: LLVMType i32 from: (LLVMValue global: '__kal_trap' type: LLVMType ptr) align: 4.
	b
		condBr: (b
				 and: (b icmp: #ult lhs: rVal rhs: (params at: 6))
				 and: (b icmp: #eq lhs: trap32 rhs: (LLVMValue i32: 0)))
		then: rowBodyBlk
		else: writeOutBlk.

	b positionAtEnd: rowBodyBlk.
	rowIdx := b add: (params at: 7) and: rVal.
	yVal := b fadd: (params at: 3) and: (b fmul: (b sitofp: rowIdx to: LLVMType double) and: (params at: 4)).
	b store: (LLVMValue i64: 0) to: cSlot align: 8.
	b br: colCondBlk.

	b positionAtEnd: colCondBlk.
	cVal := b load: LLVMType i64 from: cSlot align: 8.
	trap32 := b load: LLVMType i32 from: (LLVMValue global: '__kal_trap' type: LLVMType ptr) align: 4.
	b
		condBr: (b
				 and: (b icmp: #ult lhs: cVal rhs: (params at: 5))
				 and: (b icmp: #eq lhs: trap32 rhs: (LLVMValue i32: 0)))
		then: colBodyBlk
		else: rowIncBlk.

	b positionAtEnd: colBodyBlk.
	KaleidoscopeOrcJIT new emitResetPerCallCountersWithBuilder: b.
	xVal := b fadd: (params at: 1) and: (b fmul: (b sitofp: cVal to: LLVMType double) and: (params at: 2)).
	kVal := b
		        call: (KaleidoscopeCodegen mangledUserFunctionName: kernelFunctionName)
		        returnType: LLVMType double
		        args: { xVal. yVal }
		        name: 'kval'.
	flatIdx := b add: (b binaryOp: 'mul' lhs: rVal rhs: (params at: 5) name: 'roff') and: cVal.
	tileDst := b
		           gepTyped: LLVMType double
		           ptr: (LLVMValue global: '__kal_tile_buf' type: LLVMType ptr)
		           index: flatIdx.
	b store: kVal to: tileDst align: 8.
	b store: (b add: cVal and: (LLVMValue i64: 1)) to: cSlot align: 8.
	b br: colCondBlk.

	b positionAtEnd: rowIncBlk.
	b store: (b add: rVal and: (LLVMValue i64: 1)) to: rSlot align: 8.
	b br: rowCondBlk
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> emitTileOutputCopyTotalPixels: totPix pLenSlot: pLenSlot function: fn writeOutBlock: writeOutBlk failBlock: failBlk builder: b [

	| oLenSlot iSlot copyCondBlk copyBodyBlk doneBlk storeTrapBlk oOop2 pOop2 pPtr2 oPtr2 trap32 iVal dVal trueOop |
	oLenSlot := b entryAlloca: LLVMType i64 name: 'olen' align: 8.
	iSlot := b entryAlloca: LLVMType i64 name: 'i' align: 8.
	storeTrapBlk := fn appendBlock: 'store.trap'.
	copyCondBlk := fn appendBlock: 'copy.cond'.
	copyBodyBlk := fn appendBlock: 'copy.body'.
	doneBlk := fn appendBlock: 'done'.

	b positionAtEnd: writeOutBlk.
	oOop2 := b call: 'llvmir_prim_stack_value' returnType: LLVMType i64 args: { (LLVMValue i64: 0) }.
	pOop2 := b call: 'llvmir_prim_stack_value' returnType: LLVMType i64 args: { (LLVMValue i64: 1) }.
	b store: (LLVMValue i64: 0) to: pLenSlot align: 8.
	b store: (LLVMValue i64: 0) to: oLenSlot align: 8.
	pPtr2 := b call: 'llvmir_prim_writable_bytes_data' returnType: LLVMType ptr args: { pOop2. pLenSlot }.
	oPtr2 := b call: 'llvmir_prim_writable_bytes_data' returnType: LLVMType ptr args: { oOop2. oLenSlot }.
	b
		condBr: (b
				 or: (b
						  or: (b icmp: #eq lhs: pPtr2 rhs: LLVMValue nullPtr)
						  and: (b icmp: #eq lhs: oPtr2 rhs: LLVMValue nullPtr))
				 and: (b
						  or: (b icmp: #slt lhs: (b load: LLVMType i64 from: pLenSlot align: 8) rhs: (LLVMValue i64: 64))
						  and: (b
								   icmp: #slt
								   lhs: (b load: LLVMType i64 from: oLenSlot align: 8)
								   rhs: (b shl: totPix by: (LLVMValue i64: 3)))))
		then: failBlk
		else: storeTrapBlk.

	b positionAtEnd: storeTrapBlk.
	trap32 := b load: LLVMType i32 from: (LLVMValue global: '__kal_trap' type: LLVMType ptr) align: 4.
	b
		store: (b sext: trap32 to: LLVMType i64)
		to: (b gepTyped: LLVMType i64 ptr: pPtr2 index: 7)
		align: 8.
	b store: (LLVMValue i64: 0) to: iSlot align: 8.
	b br: copyCondBlk.

	b positionAtEnd: copyCondBlk.
	iVal := b load: LLVMType i64 from: iSlot align: 8.
	b condBr: (b icmp: #ult lhs: iVal rhs: totPix) then: copyBodyBlk else: doneBlk.

	b positionAtEnd: copyBodyBlk.
	dVal := b
		        load: LLVMType double
		        from: (b gepTyped: LLVMType double ptr: (LLVMValue global: '__kal_tile_buf' type: LLVMType ptr) index: iVal)
		        align: 8.
	b store: dVal to: (b gepTyped: LLVMType double ptr: oPtr2 index: iVal) align: 8.
	b store: (b add: iVal and: (LLVMValue i64: 1)) to: iSlot align: 8.
	b br: copyCondBlk.

	b positionAtEnd: doneBlk.
	trueOop := b call: 'llvmir_prim_true_obj' returnType: LLVMType i64 args: #(  ).
	b call: 'llvmir_prim_pop_then_push' returnType: LLVMType void args: { (LLVMValue i64: 4). trueOop }.
	b retVoid
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> loadTileParametersFrom: pPtr1 withBuilder: b [

	| xMinVal dxVal yMinVal dyVal wVal rowsVal rowStartVal |
	xMinVal := b load: LLVMType double from: pPtr1 align: 8.
	dxVal := b load: LLVMType double from: (b gepTyped: LLVMType double ptr: pPtr1 index: 1) align: 8.
	yMinVal := b load: LLVMType double from: (b gepTyped: LLVMType double ptr: pPtr1 index: 2) align: 8.
	dyVal := b load: LLVMType double from: (b gepTyped: LLVMType double ptr: pPtr1 index: 3) align: 8.
	wVal := b load: LLVMType i64 from: (b gepTyped: LLVMType i64 ptr: pPtr1 index: 4) align: 8.
	rowsVal := b load: LLVMType i64 from: (b gepTyped: LLVMType i64 ptr: pPtr1 index: 5) align: 8.
	rowStartVal := b load: LLVMType i64 from: (b gepTyped: LLVMType i64 ptr: pPtr1 index: 6) align: 8.
	^ { xMinVal. dxVal. yMinVal. dyVal. wVal. rowsVal. rowStartVal }
]

{ #category : 'finalization' }
KaleidoscopeMandelbrotRenderer >> dispose [

	lastIRString := ''.
	lastCompileMicroseconds := 0.
	lastRunMicroseconds := 0
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> effectiveRowsPerTile [

	^ (((4096 // (width max: 1)) max: 1) min: rowsPerTile) max: 1
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> height [

	^ height
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> height: anInteger [

	height := self validateDimension: anInteger named: 'height'
]

{ #category : 'initialization' }
KaleidoscopeMandelbrotRenderer >> initialize [

	super initialize.
	kernelFunctionName := 'mandelconverge'.
	xMin := -2.1.
	xMax := 0.7.
	yMin := -1.2.
	yMax := 1.2.
	width := 240.
	height := 180.
	rowsPerTile := 16.
	maxIterations := 255.
	maxTileSteps := nil.
	optimizationLevel := 3.
	palette := #classicTwilight.
	lastCompileMicroseconds := 0.
	lastRunMicroseconds := 0.
	lastIRString := ''
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> kernelFunctionName [

	^ kernelFunctionName
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> kernelFunctionName: aString [

	kernelFunctionName := aString
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> lastCompileMicroseconds [

	^ lastCompileMicroseconds
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> lastIRString [

	^ lastIRString
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> lastRunMicroseconds [

	^ lastRunMicroseconds
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> maxIterations [

	^ maxIterations
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> maxIterations: anInteger [

	maxIterations := anInteger max: 1
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> maxTileSteps [

	| tilePixelCount |
	maxTileSteps ifNotNil: [ ^ maxTileSteps ].
	tilePixelCount := (width max: 1) * (self effectiveRowsPerTile min: (height max: 1)).
	^ (tilePixelCount * 65536) max: 20000000
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> maxTileSteps: anIntegerOrNil [

	anIntegerOrNil ifNil: [
		maxTileSteps := nil.
		^ self ].
	(anIntegerOrNil isInteger and: [ anIntegerOrNil >= 1 ]) ifFalse: [
		self error: 'maxTileSteps must be a positive integer' ].
	maxTileSteps := anIntegerOrNil
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> optimizationLevel [

	^ optimizationLevel ifNil: [ 3 ]
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> optimizationLevel: anInteger [

	(anInteger isInteger and: [ anInteger between: 0 and: 3 ]) ifFalse: [
		self error: 'optimizationLevel must be an integer in 0..3' ].
	optimizationLevel := anInteger
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> palette [

	^ palette
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> palette: aSymbol [

	palette := aSymbol
]

{ #category : 'rendering' }
KaleidoscopeMandelbrotRenderer >> renderEvalResult [

	| form |
	form := self renderForm.
	^ KaleidoscopeEvalResult new
		  renderedForm: form;
		  irString: lastIRString;
		  backendUsed: session effectiveBackend;
		  optimizationLevel: self optimizationLevel;
		  compileMicroseconds: lastCompileMicroseconds;
		  runMicroseconds: lastRunMicroseconds;
		  yourself
]

{ #category : 'rendering' }
KaleidoscopeMandelbrotRenderer >> renderFloatGrid [

	| defs exts customSyms effBackend fnNode dx dy |
	session ifNil: [
		KaleidoscopeCodegenError signal: 'Renderer requires a KaleidoscopeSession' at: nil ].
	self
		validateDimension: width named: 'width';
		validateDimension: height named: 'height';
		validateDimension: rowsPerTile named: 'rowsPerTile'.
	session withSessionLock: [
		defs := session definitions.
		exts := session externals.
		customSyms := session customExternalSymbols.
		effBackend := session effectiveBackend ].
	fnNode := defs at: kernelFunctionName ifAbsent: [
		          KaleidoscopeCodegenError
			          signal: 'Unknown 2D kernel function: ' , kernelFunctionName
			          at: nil ].
	fnNode prototype arity = 2 ifFalse: [
		KaleidoscopeCodegenError
			signal: '2D kernel function ' , kernelFunctionName , ' must accept 2 arguments (x y)'
			at: fnNode location ].
	dx := width > 1
		      ifTrue: [ (xMax - xMin) asFloat / (width - 1) asFloat ]
		      ifFalse: [ 0.0 ].
	dy := height > 1
		      ifTrue: [ (yMax - yMin) asFloat / (height - 1) asFloat ]
		      ifFalse: [ 0.0 ].
	^ effBackend == #orc
		  ifTrue: [
			  self
				  renderFloatGridWithOrcDefinitions: defs
				  externals: exts
				  customSymbols: customSyms
				  dx: dx
				  dy: dy ]
		  ifFalse: [
			  self
				  renderFloatGridWithInterpreterDefinitions: defs
				  externals: exts
				  customSymbols: customSyms
				  dx: dx
				  dy: dy ]
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> renderFloatGridWithInterpreterDefinitions: defsDict externals: extsDict customSymbols: customSyms dx: dx dy: dy [

	| grid tileRows interp t0 rowStart |
	lastIRString := ((KaleidoscopeCodegen new
		                  definitions: defsDict;
		                  externals: extsDict;
		                  customExternalSymbols: customSyms;
		                  debugInfo: session debugInfo;
		                  sourceFilename: session sourceFilename;
		                  sourceDirectory: session sourceDirectory;
		                  isOptimized: self optimizationLevel > 0;
		                  yourself) emitModuleForNodes: #(  )) printIR.
	lastCompileMicroseconds := 0.
	grid := Array new: width * height.
	tileRows := self effectiveRowsPerTile.
	interp := KaleidoscopeInterpreter new
		          definitions: defsDict;
		          externals: extsDict;
		          customExternalSymbols: customSyms;
		          maxCallDepth: session maxCallDepth;
		          maxLoopSteps: session maxLoopSteps;
		          maxTileSteps: self maxTileSteps;
		          yourself.
	t0 := Time microsecondClockValue.
	rowStart := 0.
	[ rowStart < height ] whileTrue: [
		| rowsInTile |
		rowsInTile := tileRows min: height - rowStart.
		session withSessionLock: [
			session withInterpreterEvaluationDo: [
				interp resetTileSteps.
				0 to: rowsInTile - 1 do: [ :r |
					| rowIdx y |
					rowIdx := rowStart + r.
					y := yMin asFloat + (rowIdx asFloat * dy).
					0 to: width - 1 do: [ :c |
						| x val |
						x := xMin asFloat + (c asFloat * dx).
						interp resetExecutionCounters.
						val := interp
							       evaluateCallNamed: kernelFunctionName
							       arguments: { x. y }
							       at: nil.
						grid at: rowIdx * width + c + 1 put: val ] ] ] ].
		rowStart := rowStart + rowsInTile.
		rowStart < height ifTrue: [ Processor yield ] ].
	lastRunMicroseconds := Time microsecondClockValue - t0 max: 0.
	^ grid
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> renderFloatGridWithOrcDefinitions: defsDict externals: extsDict customSymbols: customSyms dx: dx dy: dy [

	| eng mod ir tileRows grid paramsBuf tileOutBuf t0 unit t1 rowStart t2 |
	lastIRString := ((KaleidoscopeCodegen new
		                  definitions: defsDict;
		                  externals: extsDict;
		                  customExternalSymbols: customSyms;
		                  debugInfo: session debugInfo;
		                  sourceFilename: session sourceFilename;
		                  sourceDirectory: session sourceDirectory;
		                  isOptimized: self optimizationLevel > 0;
		                  yourself) emitModuleForNodes: #(  )) printIR.
	mod := self
		       buildTilePrimitiveModuleForDefinitions: defsDict
		       externals: extsDict
		       customSymbols: customSyms.
	ir := mod printIR.
	tileRows := self effectiveRowsPerTile.
	grid := Array new: width * height.
	paramsBuf := ByteArray new: 64.
	tileOutBuf := ByteArray new: tileRows * width * 8.

	session withSessionLock: [
		eng := session ensureOrcEngineReady.
		t0 := Time microsecondClockValue.
		unit := eng
			        compilePrimitiveIR: ir
			        symbol: '__kal_grid_tile_prim'
			        name: 'kaleidoscope_grid_tile'
			        optLevel: self optimizationLevel.
		t1 := Time microsecondClockValue ].
	[
		paramsBuf
			doubleAt: 1 put: xMin asFloat;
			doubleAt: 9 put: dx;
			doubleAt: 17 put: yMin asFloat;
			doubleAt: 25 put: dy;
			unsignedLongLongAt: 33 put: width.
		rowStart := 0.
		[ rowStart < height ] whileTrue: [
			| rowsInTile trapCode count baseIdx |
			rowsInTile := tileRows min: height - rowStart.
			session withSessionLock: [
				paramsBuf
					unsignedLongLongAt: 41 put: rowsInTile;
					unsignedLongLongAt: 49 put: rowStart;
					unsignedLongLongAt: 57 put: 0.
				session withNativeInvokeDo: [
					eng invokePrimitiveUnit: unit with: paramsBuf with: tileOutBuf ] ].
			trapCode := paramsBuf unsignedLongLongAt: 57.
			trapCode ~= 0 ifTrue: [
				unit ifNotNil: [ :u |
					unit := nil.
					[ eng retireCodeUnit: u ] on: Error do: [ :ignore | ] ] ].
			KaleidoscopeOrcJIT new
				checkExecutionTrapCode: trapCode
				maxCallDepth: session maxCallDepth
				maxLoopSteps: session maxLoopSteps
				maxTileSteps: self maxTileSteps
				maxStackBytes: session maxStackBytes.
			count := rowsInTile * width.
			baseIdx := rowStart * width.
			1 to: count do: [ :k |
				grid at: baseIdx + k put: (tileOutBuf doubleAt: (k - 1) * 8 + 1) ].
			rowStart := rowStart + rowsInTile.
			rowStart < height ifTrue: [ Processor yield ] ].
		t2 := Time microsecondClockValue ]
		ensure: [
			unit ifNotNil: [ :u |
				unit := nil.
				[ eng retireCodeUnit: u ] on: Error do: [ :ignore | ] ] ].

	lastCompileMicroseconds := t1 - t0 max: 0.
	lastRunMicroseconds := t2 - t1 max: 0.
	^ grid
]

{ #category : 'rendering' }
KaleidoscopeMandelbrotRenderer >> renderForm [

	| grid formCls bmpCls bits |
	grid := self renderFloatGrid.
	formCls := Smalltalk globals at: #Form ifAbsent: [
		           self error: 'Form class is not present in this image' ].
	bmpCls := Smalltalk globals at: #Bitmap ifAbsent: [
		          self error: 'Bitmap class is not present in this image' ].
	bits := bmpCls new: width * height.
	1 to: grid size do: [ :idx |
		bits
			at: idx
			put: (self class
					 colorWordForValue: (grid at: idx)
					 maxIterations: maxIterations
					 palette: palette) ].
	^ (formCls extent: width @ height depth: 32)
		  setExtent: width @ height depth: 32 bits: bits;
		  yourself
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> rowsPerTile [

	^ rowsPerTile
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> rowsPerTile: anInteger [

	rowsPerTile := self validateDimension: anInteger named: 'rowsPerTile'
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> session [

	^ session
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> session: aKaleidoscopeSession [

	session := aKaleidoscopeSession
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> width [

	^ width
]

{ #category : 'private' }
KaleidoscopeMandelbrotRenderer >> validateDimension: anObject named: aLabelString [

	(anObject isInteger and: [ anObject between: 1 and: self class maxDimension ])
		ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Fractal ' , aLabelString , ' must be an integer between 1 and '
					, self class maxDimension asString , ', got ' , anObject printString
				at: nil ].
	^ anObject
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> width: anInteger [

	width := self validateDimension: anInteger named: 'width'
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> xMax [

	^ xMax
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> xMax: aNumber [

	xMax := aNumber asFloat
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> xMin [

	^ xMin
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> xMin: aNumber [

	xMin := aNumber asFloat
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> yMax [

	^ yMax
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> yMax: aNumber [

	yMax := aNumber asFloat
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> yMin [

	^ yMin
]

{ #category : 'accessing' }
KaleidoscopeMandelbrotRenderer >> yMin: aNumber [

	yMin := aNumber asFloat
]
