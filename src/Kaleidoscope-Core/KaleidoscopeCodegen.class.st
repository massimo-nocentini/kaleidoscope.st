"
I lower Kaleidoscope AST nodes (`KaleidoscopeASTNode`) into an `LLVMModule` using `llvm.st`'s `LLVMModule`, `LLVMFunction`, `LLVMIRBuilder`, `LLVMType`, and `LLVMValue`.

Key invariants:
- `C1`: Every user-defined Kaleidoscope function `name` emits under `'kal.fn.' , name` so LLVM `TargetLibraryInfo` never folds user functions (`exp`, `memset`, etc.) as C library calls at `-O1..-O3`; only `extern` C declarations (other than session-captured `putchard`/`printd`) retain raw C symbol names.
- `L4`: All floating-point constants emit exact 64-bit IEEE-754 hex literals via `LLVMValue f64:`.
- `L5`: Modules referencing external C functions enable `!llvmir.orc.extern_c` dynamically via `LLVMModule >> #enableExternalCFunctions`.
"
Class {
	#name : 'KaleidoscopeCodegen',
	#superclass : 'Object',
	#instVars : [
		'module',
		'builder',
		'currentFunctionName',
		'namedValues',
		'definitions',
		'externals',
		'customExternalSymbols',
		'captureStandardIO',
		'functionLinkage',
		'prepopulateHook',
		'enableRuntimeGuards',
		'maxCallDepth',
		'maxLoopSteps',
		'maxStackBytes',
		'maxTileSteps',
		'reachableOnly',
		'rootFunctionNames',
		'exportCABI',
		'topLevelSymbolName',
		'debugInfo',
		'sourceFilename',
		'sourceDirectory',
		'isOptimized',
		'dwarfFileId',
		'dwarfCompileUnitId',
		'dwarfDoubleTypeId',
		'currentSubprogramId',
		'currentDebugScopeId'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'compiling' }
KaleidoscopeCodegen class >> compileNodesToModule: anASTNodeCollection [

	^ self new emitModuleForNodes: anASTNodeCollection
]

{ #category : 'compiling' }
KaleidoscopeCodegen class >> compileScriptToModule: aSourceString [

	^ self compileNodesToModule: (KaleidoscopeParser parseScript: aSourceString)
]

{ #category : 'mangling' }
KaleidoscopeCodegen class >> mangledUserFunctionName: aKaleidoscopeNameString [

	^ 'kal.fn.' , aKaleidoscopeNameString
]

{ #category : 'mangling' }
KaleidoscopeCodegen class >> hexBytesForOperatorString: anOpString [

	| hexDigits bytes |
	hexDigits := '0123456789abcdef'.
	bytes := (anOpString ifNil: [ '' ]) asString utf8Encoded.
	^ String streamContents: [ :s |
		  bytes do: [ :b |
			  s
				  nextPut: (hexDigits at: (b bitShift: -4) + 1);
				  nextPut: (hexDigits at: (b bitAnd: 16r0F) + 1) ] ]
]

{ #category : 'mangling' }
KaleidoscopeCodegen class >> isValidExportedCIdentifier: aNameString [

	| bytes firstByte |
	(aNameString isString and: [ aNameString isNotEmpty ]) ifFalse: [ ^ false ].
	(#( '__pharo_orc_' 'llvmir_' '__kal_' ) anySatisfy: [ :prefix |
		 aNameString beginsWith: prefix ]) ifTrue: [ ^ false ].
	bytes := aNameString utf8Encoded.
	firstByte := bytes first.
	((firstByte between: 65 and: 90)
		 or: [ (firstByte between: 97 and: 122) or: [ firstByte = 95 ] ])
		ifFalse: [ ^ false ].
	^ bytes allSatisfy: [ :b |
		  (b between: 65 and: 90)
			  or: [ (b between: 97 and: 122)
			  or: [ (b between: 48 and: 57) or: [ b = 95 ] ] ] ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> exportedSymbolNameForUserFunctionNamed: aKaleidoscopeNameString [

	| proto loc sym |
	aKaleidoscopeNameString = '__anon_expr' ifTrue: [
		sym := self topLevelSymbolName.
		(self class isValidExportedCIdentifier: sym) ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Invalid or reserved top-level exported C symbol name: ' , sym printString
				at: nil ].
		^ sym ].
	proto := (definitions at: aKaleidoscopeNameString ifAbsent: [ nil ])
		         ifNotNil: [ :fnNode | fnNode prototype ]
		         ifNil: [ externals at: aKaleidoscopeNameString ifAbsent: [ nil ] ].
	loc := proto ifNotNil: [ proto location ].
	(proto notNil and: [ proto isUnaryOp ]) ifTrue: [
		^ '__kal_unary_' , (self class hexBytesForOperatorString: proto operatorChar) ].
	(proto notNil and: [ proto isBinaryOp ]) ifTrue: [
		^ '__kal_binary_' , (self class hexBytesForOperatorString: proto operatorChar) ].
	(self class isValidExportedCIdentifier: aKaleidoscopeNameString) ifFalse: [
		KaleidoscopeCodegenError
			signal: 'Invalid or reserved exported C symbol name: ' , aKaleidoscopeNameString
			at: loc ].
	^ aKaleidoscopeNameString
]

{ #category : 'private' }
KaleidoscopeCodegen >> symbolNameForUserFunctionNamed: aKaleidoscopeNameString [

	^ self exportCABI
		  ifTrue: [ self exportedSymbolNameForUserFunctionNamed: aKaleidoscopeNameString ]
		  ifFalse: [ self class mangledUserFunctionName: aKaleidoscopeNameString ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> effectiveFunctionAttributes [

	^ self exportCABI
		  ifTrue: [ 'nounwind "no-builtins"' ]
		  ifFalse: [ 'nounwind' ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> beginFunctionNamed: aKaleidoscopeNameString paramNames: aParamNamesArray bodyBlock: aBodyValuable [

	^ self
		  beginFunctionNamed: aKaleidoscopeNameString
		  paramNames: aParamNamesArray
		  location: nil
		  bodyLocation: nil
		  bodyBlock: aBodyValuable
]

{ #category : 'private' }
KaleidoscopeCodegen >> beginFunctionNamed: aKaleidoscopeNameString paramNames: aParamNamesArray location: aSourceLocationOrNil bodyLocation: aBodyLocationOrNil bodyBlock: aBodyValuable [

	| mangledName paramTypes fn entryBlk guarded retVal prevFnName prevSubprogramId prevDebugScopeId fnLine fnCol spId protoLocId |
	prevFnName := currentFunctionName.
	prevSubprogramId := currentSubprogramId.
	prevDebugScopeId := currentDebugScopeId.
	currentFunctionName := aKaleidoscopeNameString.
	^ [
		  mangledName := self symbolNameForUserFunctionNamed: aKaleidoscopeNameString.
		  paramTypes := Array new: aParamNamesArray size withAll: LLVMType double.
		  fn := module
			        defineFunction: mangledName
			        returnType: LLVMType double
			        paramTypes: paramTypes
			        paramNames: aParamNamesArray
			        attributes: self effectiveFunctionAttributes.
		  functionLinkage ifNotNil: [ :lnk | fn linkage: lnk ].
		  self debugInfo ifTrue: [
			  | subTypeIds subTypeId displayName |
			  fnLine := (aSourceLocationOrNil ifNotNil: [ :l | l line ] ifNil: [ 1 ]) max: 1.
			  fnCol := (aSourceLocationOrNil ifNotNil: [ :l | l column ] ifNil: [ 1 ]) max: 1.
			  subTypeIds := Array new: aParamNamesArray size + 1 withAll: dwarfDoubleTypeId.
			  subTypeId := module addDwarfSubroutineTypeIds: subTypeIds.
			  displayName := (aKaleidoscopeNameString = '__anon_expr' and: [ self exportCABI ])
				                 ifTrue: [ self topLevelSymbolName ]
				                 ifFalse: [ aKaleidoscopeNameString ].
			  spId := module
				          addDwarfSubprogramNamed: displayName
				          linkageName: mangledName
				          fileId: dwarfFileId
				          line: fnLine
				          typeId: subTypeId
				          unitId: dwarfCompileUnitId
				          isLocal: functionLinkage = 'internal'
				          isOptimized: self isOptimized.
			  fn debugSubprogramId: spId.
			  currentSubprogramId := spId.
			  currentDebugScopeId := spId.
			  protoLocId := module
				                ensureDwarfLocationLine: fnLine
				                column: fnCol
				                scopeId: spId ].
		  entryBlk := fn appendBlock: 'entry'.
		  builder := LLVMIRBuilder new
			             positionAtEnd: entryBlk;
			             yourself.
		  builder clearDebugLocation.
		  guarded := self enableRuntimeGuards and: [ aKaleidoscopeNameString ~= '__anon_expr' ].
		  guarded ifTrue: [ self emitFunctionEntryDepthGuardIn: fn ].
		  namedValues := Dictionary new.
		  aParamNamesArray withIndexDo: [ :argName :idx |
			  | slot |
			  slot := builder
				          entryAlloca: LLVMType double
				          name: argName
				          align: 8.
			  (self debugInfo and: [ currentSubprogramId notNil ]) ifTrue: [
				  | paramVarId |
				  paramVarId := module
					                addDwarfLocalVariableNamed: argName
					                argIndex: idx
					                scopeId: currentSubprogramId
					                fileId: dwarfFileId
					                line: fnLine
					                typeId: dwarfDoubleTypeId.
				  builder
					  dbgDeclareAlloca: slot
					  variableId: paramVarId
					  locationId: protoLocId ].
			  builder store: (fn argumentAt: idx) to: slot align: 8.
			  namedValues at: argName put: slot ].
		  self emitDebugLocationForLocation:
			  (aBodyLocationOrNil ifNil: [ aSourceLocationOrNil ]).
		  retVal := aBodyValuable value.
		  guarded ifTrue: [ self emitFunctionExitDepthDecrement ].
		  builder ret: retVal.
		  fn ]
		  ensure: [
			  builder ifNotNil: [ builder clearDebugLocation ].
			  currentDebugScopeId := prevDebugScopeId.
			  currentSubprogramId := prevSubprogramId.
			  currentFunctionName := prevFnName ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> callerContextSuffix [

	(currentFunctionName isNil or: [ currentFunctionName = '__anon_expr' ])
		ifTrue: [ ^ '' ].
	^ ' (in function ' , currentFunctionName , ')'
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> captureStandardIO [

	^ captureStandardIO == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> captureStandardIO: aBoolean [

	captureStandardIO := aBoolean == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> customExternalSymbols: aCollection [

	customExternalSymbols := aCollection asSet
]

{ #category : 'private' }
KaleidoscopeCodegen >> cAbiParamTypesForExternPrototype: aPrototypeNode targetSymbol: aTargetSymbolString [

	(aPrototypeNode arity = 2 and: [
		 (customExternalSymbols includes: aTargetSymbolString) not ]) ifTrue: [
		(aTargetSymbolString = 'ldexp' or: [ aTargetSymbolString = 'scalbn' ])
			ifTrue: [
				^ {
					  LLVMType double.
					  LLVMType i32 } ].
		(aTargetSymbolString = 'jn' or: [ aTargetSymbolString = 'yn' ])
			ifTrue: [
				^ {
					  LLVMType i32.
					  LLVMType double } ] ].
	^ Array new: aPrototypeNode arity withAll: LLVMType double
]

{ #category : 'private' }
KaleidoscopeCodegen >> declareExternPrototypeIfNeeded: aPrototypeNode targetSymbol: aTargetSymbolString [

	| paramTypes |
	aTargetSymbolString = 'kal.rt.cbrt' ifTrue: [
		self ensureRuntimeRefinedCbrtDefined.
		^ self ].
	paramTypes := self
		              cAbiParamTypesForExternPrototype: aPrototypeNode
		              targetSymbol: aTargetSymbolString.
	module
		declareFunction: aTargetSymbolString
		returnType: LLVMType double
		paramTypes: paramTypes.
	(self exportCABI not and: [ (aTargetSymbolString beginsWith: 'kal.rt.') not ]) ifTrue: [
		module enableExternalCFunctions ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> ensureRuntimeRefinedCbrtDefined [

	| fn entryBlk passthroughBlk checkFinBlk checkSmallBlk scaleUpBlk checkLargeBlk scaleDownBlk noScaleBlk refineBlk cb xArg ax isZero raw isFin isSmall sxUp isLarge sxDown sx scaleOut y0 p negZero negP ep negSx r1 epY0 r denom corr y1 res |
	(module functions anySatisfy: [ :f | f name = 'kal.rt.cbrt' ]) ifTrue: [ ^ self ].
	module
		declareFunction: 'cbrt'
		returnType: LLVMType double
		paramTypes: { LLVMType double }.
	module
		declareFunction: 'llvm.fabs.f64'
		returnType: LLVMType double
		paramTypes: { LLVMType double }.
	module
		declareFunction: 'llvm.fma.f64'
		returnType: LLVMType double
		paramTypes: {
				LLVMType double.
				LLVMType double.
				LLVMType double }.
	module enableExternalCFunctions.

	fn := module
		      defineFunction: 'kal.rt.cbrt'
		      returnType: LLVMType double
		      paramTypes: { LLVMType double }
		      paramNames: #( 'x' ).
	fn linkage: 'internal'.
	entryBlk := fn appendBlock: 'entry'.
	passthroughBlk := fn appendBlock: 'passthrough'.
	checkFinBlk := fn appendBlock: 'check.fin'.
	checkSmallBlk := fn appendBlock: 'check.small'.
	scaleUpBlk := fn appendBlock: 'scale.up'.
	checkLargeBlk := fn appendBlock: 'check.large'.
	scaleDownBlk := fn appendBlock: 'scale.down'.
	noScaleBlk := fn appendBlock: 'scale.none'.
	refineBlk := fn appendBlock: 'refine'.

	cb := LLVMIRBuilder new.
	xArg := fn argumentAt: 1.
	cb positionAtEnd: entryBlk.
	ax := cb
		      call: 'llvm.fabs.f64'
		      returnType: LLVMType double
		      args: { xArg }
		      name: 'ax'.
	isZero := cb fcmp: #oeq lhs: ax rhs: (LLVMValue f64: 0.0).
	cb condBr: isZero then: passthroughBlk else: checkFinBlk.

	cb positionAtEnd: passthroughBlk.
	raw := cb
		       call: 'cbrt'
		       returnType: LLVMType double
		       args: { xArg }
		       name: 'raw'.
	cb ret: raw.

	cb positionAtEnd: checkFinBlk.
	isFin := cb fcmp: #olt lhs: ax rhs: (LLVMValue f64: Float infinity).
	cb condBr: isFin then: checkSmallBlk else: passthroughBlk.

	cb positionAtEnd: checkSmallBlk.
	isSmall := cb fcmp: #olt lhs: ax rhs: (LLVMValue f64: (1.0 timesTwoPower: -200)).
	cb condBr: isSmall then: scaleUpBlk else: checkLargeBlk.

	cb positionAtEnd: scaleUpBlk.
	sxUp := cb fmul: xArg and: (LLVMValue f64: (1.0 timesTwoPower: 225)).
	cb br: refineBlk.

	cb positionAtEnd: checkLargeBlk.
	isLarge := cb fcmp: #ogt lhs: ax rhs: (LLVMValue f64: (1.0 timesTwoPower: 200)).
	cb condBr: isLarge then: scaleDownBlk else: noScaleBlk.

	cb positionAtEnd: scaleDownBlk.
	sxDown := cb fmul: xArg and: (LLVMValue f64: (1.0 timesTwoPower: -225)).
	cb br: refineBlk.

	cb positionAtEnd: noScaleBlk.
	cb br: refineBlk.

	cb positionAtEnd: refineBlk.
	sx := cb
		      phi: LLVMType double
		      incoming: {
				      (sxUp -> scaleUpBlk).
				      (sxDown -> scaleDownBlk).
				      (xArg -> noScaleBlk) }.
	scaleOut := cb
		            phi: LLVMType double
		            incoming: {
				            ((LLVMValue f64: (1.0 timesTwoPower: -75)) -> scaleUpBlk).
				            ((LLVMValue f64: (1.0 timesTwoPower: 75)) -> scaleDownBlk).
				            ((LLVMValue f64: 1.0) -> noScaleBlk) }.
	y0 := cb
		      call: 'cbrt'
		      returnType: LLVMType double
		      args: { sx }
		      name: 'y0'.
	p := cb fmul: y0 and: y0.
	negZero := LLVMValue f64: -1.0 * 0.0.
	negP := cb fsub: negZero and: p.
	ep := cb
		      call: 'llvm.fma.f64'
		      returnType: LLVMType double
		      args: {
				      y0.
				      y0.
				      negP }
		      name: 'ep'.
	negSx := cb fsub: negZero and: sx.
	r1 := cb
		      call: 'llvm.fma.f64'
		      returnType: LLVMType double
		      args: {
				      p.
				      y0.
				      negSx }
		      name: 'r1'.
	epY0 := cb fmul: ep and: y0.
	r := cb fadd: r1 and: epY0.
	denom := cb fmul: (LLVMValue f64: 3.0) and: p.
	corr := cb fdiv: r and: denom.
	y1 := cb fsub: y0 and: corr.
	res := cb fmul: y1 and: scaleOut.
	cb ret: res
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> definitions: aDictionary [

	definitions := aDictionary copy
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitAnonymousSequenceFunction: anonFunctionNodes [

	| firstNode |
	anonFunctionNodes size = 1 ifTrue: [
		^ self emitFunctionDefinition: anonFunctionNodes first ].
	firstNode := anonFunctionNodes first.
	^ self
		  beginFunctionNamed: '__anon_expr'
		  paramNames: #(  )
		  location: firstNode location
		  bodyLocation: firstNode body location
		  bodyBlock: [
			  | lastVal |
			  lastVal := LLVMValue f64: 0.0.
			  anonFunctionNodes do: [ :anonNode |
				  namedValues := Dictionary new.
				  lastVal := self emitExpr: anonNode body ].
			  lastVal ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitAssignmentExpr: aBinaryNode [

	| slot rhsVal |
	aBinaryNode lhs isVariableExpr ifFalse: [
		KaleidoscopeCodegenError
			signal: 'destination of ''='' must be a variable'
			at: aBinaryNode location ].
	slot := namedValues at: aBinaryNode lhs name ifAbsent: [
		        KaleidoscopeCodegenError
			        signal: 'Unknown variable name: ' , aBinaryNode lhs name
			        at: aBinaryNode lhs location ].
	rhsVal := self emitExpr: aBinaryNode rhs.
	self emitDebugLocationForNode: aBinaryNode.
	builder store: rhsVal to: slot align: 8.
	^ rhsVal
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitBuiltInBinaryOperator: anOpString lhs: lhsVal rhs: rhsVal [

	| cmp |
	anOpString = '+' ifTrue: [ ^ builder fadd: lhsVal and: rhsVal ].
	anOpString = '-' ifTrue: [ ^ builder fsub: lhsVal and: rhsVal ].
	anOpString = '*' ifTrue: [ ^ builder fmul: lhsVal and: rhsVal ].
	anOpString = '<' ifTrue: [
		cmp := builder fcmp: #ult lhs: lhsVal rhs: rhsVal.
		^ builder uitofp: cmp to: LLVMType double ].
	^ nil
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitDebugLocationForLocation: aLocationOrNil [

	| activeScopeId line col locId |
	activeScopeId := currentDebugScopeId ifNil: [ currentSubprogramId ].
	(self debugInfo and: [ activeScopeId notNil and: [ builder notNil ] ])
		ifFalse: [ ^ self ].
	line := (aLocationOrNil ifNotNil: [ :l | l line ] ifNil: [ 1 ]) max: 1.
	col := (aLocationOrNil ifNotNil: [ :l | l column ] ifNil: [ 1 ]) max: 1.
	locId := module
		         ensureDwarfLocationLine: line
		         column: col
		         scopeId: activeScopeId.
	builder currentDebugLocationId: locId
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitDebugLocationForNode: anASTNodeOrNil [

	anASTNodeOrNil ifNil: [ ^ self ].
	self emitDebugLocationForLocation: anASTNodeOrNil location
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitExpr: anASTNode [

	self emitDebugLocationForNode: anASTNode.
	^ anASTNode acceptVisitor: self
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitFunctionDefinition: aFunctionNode [

	| proto |
	proto := aFunctionNode prototype.
	^ self
		  beginFunctionNamed: proto name
		  paramNames: proto argumentNames
		  location: (proto location ifNil: [ aFunctionNode location ])
		  bodyLocation: aFunctionNode body location
		  bodyBlock: [ self emitExpr: aFunctionNode body ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitStepBudgetCheckIn: fn onTrapBranchTo: afterTrapBlk continueTo: continueBlk [

	| s0 s1 stepTrapBlk tileCheckBlk ts0 ts1 tileTrapBlk |
	stepTrapBlk := fn appendBlock: 'step.trap'.
	s0 := builder
		      load: LLVMType i64
		      from: (LLVMValue global: '__kal_steps' type: LLVMType ptr)
		      align: 8.
	s1 := builder add: s0 and: (LLVMValue i64: 1).
	builder
		store: s1
		to: (LLVMValue global: '__kal_steps' type: LLVMType ptr)
		align: 8.
	maxTileSteps
		ifNil: [
			builder
				condBr: (builder icmp: #sgt lhs: s1 rhs: (LLVMValue i64: self maxLoopSteps))
				then: stepTrapBlk
				else: continueBlk ]
		ifNotNil: [ :tileCap |
			tileCheckBlk := fn appendBlock: 'tile.step'.
			tileTrapBlk := fn appendBlock: 'tile.trap'.
			builder
				condBr: (builder icmp: #sgt lhs: s1 rhs: (LLVMValue i64: self maxLoopSteps))
				then: stepTrapBlk
				else: tileCheckBlk.
			builder positionAtEnd: tileCheckBlk.
			ts0 := builder
				       load: LLVMType i64
				       from: (LLVMValue global: '__kal_tile_steps' type: LLVMType ptr)
				       align: 8.
			ts1 := builder add: ts0 and: (LLVMValue i64: 1).
			builder
				store: ts1
				to: (LLVMValue global: '__kal_tile_steps' type: LLVMType ptr)
				align: 8.
			builder
				condBr: (builder icmp: #sgt lhs: ts1 rhs: (LLVMValue i64: tileCap))
				then: tileTrapBlk
				else: continueBlk.
			builder positionAtEnd: tileTrapBlk.
			builder
				store: (LLVMValue i32: 3)
				to: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
				align: 4.
			builder br: afterTrapBlk ].
	builder positionAtEnd: stepTrapBlk.
	builder
		store: (LLVMValue i32: 2)
		to: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
		align: 4.
	builder br: afterTrapBlk
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitFunctionEntryDepthGuardIn: fn [

	| spProbeSlot abortBlk checkBlk trapBlk stepCheckBlk bodyBlk trap0 d0 d1 spBase curSp baseGeCur stackUsed overDepth overStack |
	spProbeSlot := builder entryAlloca: LLVMType i8 name: '__sp_probe' align: 8.
	abortBlk := fn appendBlock: 'trap.abort'.
	checkBlk := fn appendBlock: 'depth.check'.
	trapBlk := fn appendBlock: 'depth.trap'.
	stepCheckBlk := fn appendBlock: 'fn.step'.
	bodyBlk := fn appendBlock: 'fn.body'.
	trap0 := builder
		         load: LLVMType i32
		         from: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
		         align: 4.
	builder
		condBr: (builder icmp: #ne lhs: trap0 rhs: (LLVMValue i32: 0))
		then: abortBlk
		else: checkBlk.
	builder positionAtEnd: abortBlk.
	builder ret: (LLVMValue f64: 0.0).

	builder positionAtEnd: checkBlk.
	d0 := builder
		      load: LLVMType i64
		      from: (LLVMValue global: '__kal_depth' type: LLVMType ptr)
		      align: 8.
	d1 := builder add: d0 and: (LLVMValue i64: 1).
	spBase := builder
		          load: LLVMType i64
		          from: (LLVMValue global: '__kal_stack_base' type: LLVMType ptr)
		          align: 8.
	curSp := builder ptrToInt: spProbeSlot type: LLVMType i64.
	baseGeCur := builder icmp: #uge lhs: spBase rhs: curSp.
	stackUsed := builder
		             select: baseGeCur
		             then: (builder sub: spBase and: curSp)
		             else: (builder sub: curSp and: spBase).
	overDepth := builder icmp: #sgt lhs: d1 rhs: (LLVMValue i64: self maxCallDepth).
	overStack := builder
		             and: (builder icmp: #ne lhs: spBase rhs: (LLVMValue i64: 0))
		             and: (builder icmp: #ugt lhs: stackUsed rhs: (LLVMValue i64: self maxStackBytes)).
	builder
		condBr: (builder or: overDepth and: overStack)
		then: trapBlk
		else: stepCheckBlk.
	builder positionAtEnd: trapBlk.
	builder
		store: (builder
				 select: overDepth
				 then: (LLVMValue i32: 1)
				 else: (LLVMValue i32: 4))
		to: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
		align: 4.
	builder ret: (LLVMValue f64: 0.0).

	builder positionAtEnd: stepCheckBlk.
	self
		emitStepBudgetCheckIn: fn
		onTrapBranchTo: abortBlk
		continueTo: bodyBlk.

	builder positionAtEnd: bodyBlk.
	builder
		store: d1
		to: (LLVMValue global: '__kal_depth' type: LLVMType ptr)
		align: 8
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitFunctionExitDepthDecrement [

	| dEnd |
	dEnd := builder
		        load: LLVMType i64
		        from: (LLVMValue global: '__kal_depth' type: LLVMType ptr)
		        align: 8.
	builder
		store: (builder sub: dEnd and: (LLVMValue i64: 1))
		to: (LLVMValue global: '__kal_depth' type: LLVMType ptr)
		align: 8
]

{ #category : 'private' }
KaleidoscopeCodegen >> constantLiveBranchForIfNode: anIfNode [

	| condVal |
	anIfNode conditionExpr isNumberExpr ifFalse: [ ^ nil ].
	condVal := anIfNode conditionExpr value asFloat.
	^ (condVal isNaN or: [ condVal = 0.0 ])
		  ifTrue: [ anIfNode elseExpr ]
		  ifFalse: [ anIfNode thenExpr ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> collectReachableFromNodes: anonNodes intoDefinitions: reachableDefs andExternals: reachableExterns [

	| worklist enqueueCallee |
	worklist := OrderedCollection new.
	enqueueCallee := [ :callee |
		                 (definitions includesKey: callee)
			                 ifTrue: [
				                 (reachableDefs includes: callee) ifFalse: [
					                 reachableDefs add: callee.
					                 worklist add: (definitions at: callee) body ] ]
			                 ifFalse: [
				                 (externals includesKey: callee) ifTrue: [
					                 reachableExterns add: callee ] ] ].
	(rootFunctionNames ifNil: [ #(  ) ]) do: [ :fnName | enqueueCallee value: fnName ].
	anonNodes do: [ :anonNode | worklist add: anonNode body ].
	[ worklist isEmpty ] whileFalse: [
		| cur liveBranch |
		cur := worklist removeLast.
		(self referencedCalleeNameForNode: cur) ifNotNil: [ :callee |
			enqueueCallee value: callee ].
		liveBranch := (cur isKindOf: KaleidoscopeIfExprNode)
			              ifTrue: [ self constantLiveBranchForIfNode: cur ]
			              ifFalse: [ nil ].
		liveBranch
			ifNotNil: [ worklist add: liveBranch ]
			ifNil: [ cur children do: [ :child | worklist add: child ] ] ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> referencedCalleeNameForNode: aNode [

	(aNode isKindOf: KaleidoscopeCallExprNode) ifTrue: [ ^ aNode callee ].
	(aNode isKindOf: KaleidoscopeBinaryExprNode) ifTrue: [
		| op |
		op := aNode operator.
		(#( '=' '+' '-' '*' '<' ) includes: op) ifTrue: [ ^ nil ].
		(op = '/' and: [ (self hasOperatorFunctionNamed: 'binary/' arity: 2) not ])
			ifTrue: [ ^ nil ].
		^ 'binary' , op ].
	(aNode isKindOf: KaleidoscopeUnaryExprNode) ifTrue: [
		| op |
		op := aNode operator.
		(op = '-' and: [ (self hasOperatorFunctionNamed: 'unary-' arity: 1) not ])
			ifTrue: [ ^ nil ].
		^ 'unary' , op ].
	^ nil
]

{ #category : 'compiling' }
KaleidoscopeCodegen >> emitModuleForNodes: anASTNodeCollection [

	| anonNodes orderedDefs reachableDefs reachableExterns |
	module := LLVMModule named: 'kaleidoscope_module'.
	dwarfFileId := nil.
	dwarfCompileUnitId := nil.
	dwarfDoubleTypeId := nil.
	currentSubprogramId := nil.
	currentDebugScopeId := nil.
	self debugInfo ifTrue: [
		dwarfFileId := module
			               addDwarfFileNamed: self sourceFilename
			               directory: self sourceDirectory.
		dwarfCompileUnitId := module
			                      enableDwarfCompileUnitFileId: dwarfFileId
			                      producer: 'kaleidoscope.st (LLVM 23)'
			                      isOptimized: self isOptimized.
		dwarfDoubleTypeId := module ensureDwarfDoubleType ].
	self enableRuntimeGuards ifTrue: [
		module addRawGlobalLine: '@__kal_depth = internal global i64 0, align 8'.
		module addRawGlobalLine: '@__kal_steps = internal global i64 0, align 8'.
		module addRawGlobalLine: '@__kal_tile_steps = internal global i64 0, align 8'.
		module addRawGlobalLine: '@__kal_stack_base = internal global i64 0, align 8'.
		module addRawGlobalLine: '@__kal_trap = internal global i32 0, align 4' ].
	orderedDefs := OrderedCollection new.
	anonNodes := OrderedCollection new.
	anASTNodeCollection do: [ :node |
		node isPrototypeNode
			ifTrue: [ externals at: node name put: node ]
			ifFalse: [
				node isAnonymous
					ifTrue: [ anonNodes add: node ]
					ifFalse: [
						definitions at: node name put: node.
						(orderedDefs includes: node name) ifFalse: [ orderedDefs add: node name ] ] ] ].
	self reachableOnly ifTrue: [
		reachableDefs := Set new.
		reachableExterns := Set new.
		self
			collectReachableFromNodes: anonNodes
			intoDefinitions: reachableDefs
			andExternals: reachableExterns ].
	prepopulateHook ifNotNil: [ prepopulateHook value: module value: self ].
	definitions keysDo: [ :k |
		(orderedDefs includes: k) ifFalse: [ orderedDefs add: k ] ].
	(self exportCABI and: [ anonNodes isNotEmpty ]) ifTrue: [
		| topSym |
		topSym := self exportedSymbolNameForUserFunctionNamed: '__anon_expr'.
		orderedDefs do: [ :defName |
			((reachableDefs isNil or: [ reachableDefs includes: defName ]) and: [
				 (self symbolNameForUserFunctionNamed: defName) = topSym ]) ifTrue: [
				KaleidoscopeCodegenError
					signal: 'Top-level expression entry symbol ''' , topSym
						, ''' collides with defined function ''' , defName , ''''
					at: (definitions at: defName) location ] ].
		externals valuesDo: [ :proto |
			(((definitions includesKey: proto name) not and: [
				  reachableExterns isNil or: [ reachableExterns includes: proto name ] ]) and: [
				 (self targetSymbolForExtern: proto) = topSym ]) ifTrue: [
				KaleidoscopeCodegenError
					signal: 'Top-level expression entry symbol ''' , topSym
						, ''' collides with extern declaration ''' , proto name , ''''
					at: proto location ] ] ].
	externals valuesDo: [ :proto |
		((definitions includesKey: proto name) not and: [
			 reachableExterns isNil or: [ reachableExterns includes: proto name ] ]) ifTrue: [
			self validateExternPrototype: proto at: proto location.
			self
				declareExternPrototypeIfNeeded: proto
				targetSymbol: (self targetSymbolForExtern: proto) ] ].
	orderedDefs do: [ :defName |
		(reachableDefs isNil or: [ reachableDefs includes: defName ]) ifTrue: [
			self emitFunctionDefinition: (definitions at: defName) ] ].
	anonNodes isNotEmpty ifTrue: [
		self emitAnonymousSequenceFunction: anonNodes ].
	^ module
]

{ #category : 'private' }
KaleidoscopeCodegen >> emitTruthinessConditionFor: aDoubleValue [

	^ builder
		  fcmp: #one
		  lhs: aDoubleValue
		  rhs: (LLVMValue f64: 0.0)
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> enableRuntimeGuards [

	^ enableRuntimeGuards == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> enableRuntimeGuards: aBoolean [

	enableRuntimeGuards := aBoolean == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> externals: aDictionary [

	externals := aDictionary copy
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> functionLinkage: aLinkageStringOrNil [

	functionLinkage := aLinkageStringOrNil
]

{ #category : 'private' }
KaleidoscopeCodegen >> hasOperatorFunctionNamed: anOperatorFnName arity: anArity [

	definitions at: anOperatorFnName ifPresent: [ :fnNode |
		^ fnNode prototype arity = anArity ].
	externals at: anOperatorFnName ifPresent: [ :proto |
		^ proto arity = anArity ].
	^ false
]

{ #category : 'initialization' }
KaleidoscopeCodegen >> initialize [

	super initialize.
	namedValues := Dictionary new.
	definitions := Dictionary new.
	externals := Dictionary new.
	customExternalSymbols := Set new.
	captureStandardIO := false.
	functionLinkage := nil.
	enableRuntimeGuards := false.
	maxCallDepth := 2048.
	maxLoopSteps := 10000000.
	maxStackBytes := 1048576.
	maxTileSteps := nil.
	reachableOnly := false.
	rootFunctionNames := #(  ).
	exportCABI := false.
	topLevelSymbolName := 'main_expr'.
	debugInfo := false.
	sourceFilename := 'kaleidoscope.ks'.
	sourceDirectory := '.'.
	isOptimized := false
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> debugInfo [

	^ debugInfo == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> debugInfo: aBoolean [

	debugInfo := aBoolean == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> isOptimized [

	^ isOptimized == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> isOptimized: aBoolean [

	isOptimized := aBoolean == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> sourceDirectory [

	^ (sourceDirectory isNil or: [ sourceDirectory isEmpty ])
		  ifTrue: [ '.' ]
		  ifFalse: [ sourceDirectory ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> sourceDirectory: aDirectoryString [

	sourceDirectory := (aDirectoryString ifNil: [ '.' ]) asString
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> sourceFilename [

	^ (sourceFilename isNil or: [ sourceFilename isEmpty ])
		  ifTrue: [ 'kaleidoscope.ks' ]
		  ifFalse: [ sourceFilename ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> sourceFilename: aFilenameString [

	sourceFilename := (aFilenameString ifNil: [ 'kaleidoscope.ks' ]) asString
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> exportCABI [

	^ exportCABI == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> exportCABI: aBoolean [

	exportCABI := aBoolean == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> topLevelSymbolName [

	^ topLevelSymbolName ifNil: [ 'main_expr' ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> topLevelSymbolName: aSymbolNameString [

	topLevelSymbolName := aSymbolNameString asString
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> reachableOnly [

	^ reachableOnly == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> reachableOnly: aBoolean [

	reachableOnly := aBoolean == true
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> rootFunctionNames [

	^ rootFunctionNames ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> rootFunctionNames: aNameCollection [

	rootFunctionNames := aNameCollection asArray
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxTileSteps [

	^ maxTileSteps
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxTileSteps: anIntegerOrNil [

	maxTileSteps := anIntegerOrNil ifNotNil: [ :v | v max: 1 ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxStackBytes [

	^ maxStackBytes ifNil: [ 1048576 ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxStackBytes: anInteger [

	maxStackBytes := (anInteger max: 1) min: 2097152
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxCallDepth [

	^ maxCallDepth ifNil: [ 2048 ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxCallDepth: anInteger [

	maxCallDepth := anInteger max: 1
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxLoopSteps [

	^ maxLoopSteps ifNil: [ 10000000 ]
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> maxLoopSteps: anInteger [

	maxLoopSteps := anInteger max: 1
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> module [

	^ module
]

{ #category : 'accessing' }
KaleidoscopeCodegen >> prepopulateHook: aTwoArgBlock [

	prepopulateHook := aTwoArgBlock
]

{ #category : 'testing' }
KaleidoscopeCodegen >> isStandardIOExternName: aNameString [

	^ (aNameString = 'putchard' or: [ aNameString = 'printd' ]) and: [
		  (customExternalSymbols includes: aNameString) not ]
]

{ #category : 'testing' }
KaleidoscopeCodegen >> usesCapturedStandardIO [

	^ self usesCapturedStandardIOForNodes: #(  )
]

{ #category : 'testing' }
KaleidoscopeCodegen >> usesCapturedStandardIOForNodes: anASTNodeCollection [

	| reachableDefs reachableExterns anonNodes |
	self captureStandardIO ifFalse: [ ^ false ].
	self reachableOnly ifTrue: [
		anonNodes := anASTNodeCollection select: [ :n |
			             n isPrototypeNode not and: [ n isAnonymous ] ].
		reachableDefs := Set new.
		reachableExterns := Set new.
		self
			collectReachableFromNodes: anonNodes
			intoDefinitions: reachableDefs
			andExternals: reachableExterns ].
	^ #( 'putchard' 'printd' ) anySatisfy: [ :ioName |
		  (definitions includesKey: ioName) not and: [
			  (reachableExterns isNil or: [ reachableExterns includes: ioName ]) and: [
				  (self isStandardIOExternName: ioName) and: [
					  externals
						  at: ioName
						  ifPresent: [ :proto | proto arity = 1 ]
						  ifAbsent: [ false ] ] ] ] ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> pushScopedAllocaNamed: aVarNameString initialValue: anLLVMValue onto: aSavedCollection [

	^ self
		  pushScopedAllocaNamed: aVarNameString
		  initialValue: anLLVMValue
		  at: nil
		  onto: aSavedCollection
]

{ #category : 'private' }
KaleidoscopeCodegen >> pushScopedAllocaNamed: aVarNameString initialValue: anLLVMValue at: aLocationOrNil onto: aSavedCollection [

	| alloca prevScopeId activeScopeId hadOld oldSlot |
	alloca := builder
		          entryAlloca: LLVMType double
		          name: aVarNameString
		          align: 8.
	prevScopeId := currentDebugScopeId.
	activeScopeId := currentDebugScopeId ifNil: [ currentSubprogramId ].
	(self debugInfo and: [ activeScopeId notNil ]) ifTrue: [
		| varLine varCol lexScopeId localVarId locId |
		varLine := (aLocationOrNil ifNotNil: [ :l | l line ] ifNil: [ 1 ]) max: 1.
		varCol := (aLocationOrNil ifNotNil: [ :l | l column ] ifNil: [ 1 ]) max: 1.
		lexScopeId := module
			              addDwarfLexicalBlockScopeId: activeScopeId
			              fileId: dwarfFileId
			              line: varLine
			              column: varCol.
		currentDebugScopeId := lexScopeId.
		localVarId := module
			              addDwarfLocalVariableNamed: aVarNameString
			              argIndex: nil
			              scopeId: lexScopeId
			              fileId: dwarfFileId
			              line: varLine
			              typeId: dwarfDoubleTypeId.
		locId := module
			         ensureDwarfLocationLine: varLine
			         column: varCol
			         scopeId: lexScopeId.
		builder
			dbgDeclareAlloca: alloca
			variableId: localVarId
			locationId: locId.
		builder currentDebugLocationId: locId ].
	builder store: anLLVMValue to: alloca align: 8.
	hadOld := namedValues includesKey: aVarNameString.
	oldSlot := namedValues at: aVarNameString ifAbsent: [ nil ].
	aSavedCollection add: { aVarNameString. hadOld. oldSlot. prevScopeId }.
	namedValues at: aVarNameString put: alloca.
	^ alloca
]

{ #category : 'private' }
KaleidoscopeCodegen >> restoreScopedBindingsFrom: aSavedCollection [

	aSavedCollection reverseDo: [ :entry |
		entry size >= 4 ifTrue: [ currentDebugScopeId := entry at: 4 ].
		(entry at: 2)
			ifTrue: [ namedValues at: (entry at: 1) put: (entry at: 3) ]
			ifFalse: [ namedValues removeKey: (entry at: 1) ifAbsent: [ ] ] ]
]

{ #category : 'private' }
KaleidoscopeCodegen >> resolveCalleeFor: aNameString arity: argCount at: aLocation [

	definitions at: aNameString ifPresent: [ :fnNode |
		fnNode prototype arity = argCount ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Incorrect # arguments passed to ' , aNameString , ': expected '
					, fnNode prototype arity asString , ', got ' , argCount asString
					, self callerContextSuffix
				at: aLocation ].
		^ self symbolNameForUserFunctionNamed: aNameString ].
	externals at: aNameString ifPresent: [ :proto |
		| sym |
		self validateExternPrototype: proto at: aLocation.
		proto arity = argCount ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Incorrect # arguments passed to ' , aNameString , ': expected '
					, proto arity asString , ', got ' , argCount asString
					, self callerContextSuffix
				at: aLocation ].
		sym := self targetSymbolForExtern: proto.
		self declareExternPrototypeIfNeeded: proto targetSymbol: sym.
		^ sym ].
	KaleidoscopeCodegenError
		signal: 'Unknown function referenced: ' , aNameString , self callerContextSuffix
		at: aLocation
]

{ #category : 'private' }
KaleidoscopeCodegen >> targetSymbolForExtern: aPrototypeNode [

	| fnName |
	fnName := aPrototypeNode name.
	self exportCABI ifTrue: [
		aPrototypeNode isUnaryOp ifTrue: [
			^ '__kal_unary_' , (self class hexBytesForOperatorString: aPrototypeNode operatorChar) ].
		aPrototypeNode isBinaryOp ifTrue: [
			^ '__kal_binary_' , (self class hexBytesForOperatorString: aPrototypeNode operatorChar) ].
		(self class isValidExportedCIdentifier: fnName) ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Invalid or reserved exported C extern name: ' , fnName
				at: aPrototypeNode location ].
		^ fnName ].
	(self captureStandardIO and: [ aPrototypeNode arity = 1 ]) ifTrue: [
		(self isStandardIOExternName: fnName) ifTrue: [ ^ 'kal.rt.' , fnName ].
		(fnName = 'cbrt' and: [ (customExternalSymbols includes: 'cbrt') not ])
			ifTrue: [ ^ 'kal.rt.cbrt' ] ].
	^ fnName
]

{ #category : 'private' }
KaleidoscopeCodegen >> validateExternPrototype: aPrototypeNode at: aLocation [

	| fnName |
	fnName := aPrototypeNode name.
	((self isStandardIOExternName: fnName) and: [
		 aPrototypeNode arity ~= 1 ]) ifTrue: [
		KaleidoscopeCodegenError
			signal: 'Built-in extern ' , fnName , ' must declare 1 argument, got '
				, aPrototypeNode arity asString , self callerContextSuffix
			at: (aLocation ifNil: [ aPrototypeNode location ]) ]
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitBinaryExprNode: aNode [

	| op lhsVal rhsVal targetSym |
	op := aNode operator.
	op = '=' ifTrue: [ ^ self emitAssignmentExpr: aNode ].
	lhsVal := self emitExpr: aNode lhs.
	rhsVal := self emitExpr: aNode rhs.
	self emitDebugLocationForNode: aNode.
	(self emitBuiltInBinaryOperator: op lhs: lhsVal rhs: rhsVal) ifNotNil: [ :builtInVal |
		^ builtInVal ].
	(op = '/' and: [ (self hasOperatorFunctionNamed: 'binary/' arity: 2) not ]) ifTrue: [
		^ builder fdiv: lhsVal and: rhsVal ].
	targetSym := self
		             resolveCalleeFor: 'binary' , op
		             arity: 2
		             at: aNode location.
	^ builder
		  call: targetSym
		  returnType: LLVMType double
		  args: { lhsVal. rhsVal }
		  name: 'binop'
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitCallExprNode: aNode [

	| targetSym argVals paramTypes |
	targetSym := self
		             resolveCalleeFor: aNode callee
		             arity: aNode arguments size
		             at: aNode location.
	argVals := aNode arguments collect: [ :arg | self emitExpr: arg ].
	self emitDebugLocationForNode: aNode.
	(definitions includesKey: aNode callee) ifFalse: [
		externals at: aNode callee ifPresent: [ :proto |
			paramTypes := self
				              cAbiParamTypesForExternPrototype: proto
				              targetSymbol: targetSym.
			argVals := argVals withIndexCollect: [ :val :idx |
				           (paramTypes at: idx) = LLVMType i32
					           ifTrue: [
						           module
							           declareFunction: 'llvm.fptosi.sat.i32.f64'
							           returnType: LLVMType i32
							           paramTypes: { LLVMType double }.
						           builder
							           call: 'llvm.fptosi.sat.i32.f64'
							           returnType: LLVMType i32
							           args: { val } ]
					           ifFalse: [ val ] ] ] ].
	^ builder
		  call: targetSym
		  returnType: LLVMType double
		  args: argVals
		  name: 'calltmp'
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitForExprNode: aNode [

	| varName startVal saved alloca fn headerBlk loopBlk afterBlk stepVal endCondVal curVar nextVar loopCond |
	varName := aNode variableName.
	startVal := self emitExpr: aNode startExpr.
	saved := OrderedCollection new: 1.
	alloca := self
		          pushScopedAllocaNamed: varName
		          initialValue: startVal
		          at: aNode location
		          onto: saved.
	[
		self emitDebugLocationForNode: aNode.
		fn := builder currentFunction.
		self enableRuntimeGuards
			ifTrue: [
				| guardBlk stepCheckBlk trapVal |
				guardBlk := fn appendBlock: 'loop.guard'.
				stepCheckBlk := fn appendBlock: 'loop.step'.
				loopBlk := fn appendBlock: 'loop'.
				afterBlk := fn appendBlock: 'afterloop'.
				headerBlk := guardBlk.
				builder br: guardBlk.

				builder positionAtEnd: guardBlk.
				trapVal := builder
					           load: LLVMType i32
					           from: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
					           align: 4.
				builder
					condBr: (builder icmp: #ne lhs: trapVal rhs: (LLVMValue i32: 0))
					then: afterBlk
					else: stepCheckBlk.

				builder positionAtEnd: stepCheckBlk.
				self
					emitStepBudgetCheckIn: fn
					onTrapBranchTo: afterBlk
					continueTo: loopBlk ]
			ifFalse: [
				loopBlk := fn appendBlock: 'loop'.
				afterBlk := fn appendBlock: 'afterloop'.
				headerBlk := loopBlk.
				builder br: loopBlk ].

		builder positionAtEnd: loopBlk.
		self emitExpr: aNode bodyExpr.
		stepVal := aNode stepExpr
			           ifNotNil: [ :se | self emitExpr: se ]
			           ifNil: [ LLVMValue f64: 1.0 ].
		endCondVal := self emitExpr: aNode endExpr.
		self emitDebugLocationForNode: aNode.
		curVar := builder
			          load: LLVMType double
			          from: alloca
			          align: 8
			          name: varName.
		nextVar := builder fadd: curVar and: stepVal.
		builder store: nextVar to: alloca align: 8.
		loopCond := self emitTruthinessConditionFor: endCondVal.
		builder condBr: loopCond then: headerBlk else: afterBlk.

		fn blocks
			remove: afterBlk;
			add: afterBlk.
		builder positionAtEnd: afterBlk ]
		ensure: [ self restoreScopedBindingsFrom: saved ].
	^ LLVMValue f64: 0.0
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitIfExprNode: aNode [

	| condVal condBool fn thenBlk elseBlk mergeBlk thenVal thenEndBlk elseVal elseEndBlk |
	self reachableOnly ifTrue: [
		(self constantLiveBranchForIfNode: aNode) ifNotNil: [ :liveBranch |
			^ self emitExpr: liveBranch ] ].
	condVal := self emitExpr: aNode conditionExpr.
	self emitDebugLocationForNode: aNode.
	condBool := self emitTruthinessConditionFor: condVal.
	fn := builder currentFunction.
	thenBlk := fn appendBlock: 'then'.
	elseBlk := fn appendBlock: 'else'.
	mergeBlk := fn appendBlock: 'ifcont'.
	builder condBr: condBool then: thenBlk else: elseBlk.

	builder positionAtEnd: thenBlk.
	thenVal := self emitExpr: aNode thenExpr.
	thenEndBlk := builder currentBlock.
	builder br: mergeBlk.

	fn blocks
		remove: elseBlk;
		add: elseBlk.
	builder positionAtEnd: elseBlk.
	elseVal := self emitExpr: aNode elseExpr.
	elseEndBlk := builder currentBlock.
	builder br: mergeBlk.

	fn blocks
		remove: mergeBlk;
		add: mergeBlk.
	builder positionAtEnd: mergeBlk.
	self emitDebugLocationForNode: aNode.
	^ builder
		  phi: LLVMType double
		  incoming: {
				  (thenVal -> thenEndBlk).
				  (elseVal -> elseEndBlk) }
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitNumberExprNode: aNode [

	^ LLVMValue f64: aNode value
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitUnaryExprNode: aNode [

	| operandVal op targetSym |
	operandVal := self emitExpr: aNode operand.
	self emitDebugLocationForNode: aNode.
	op := aNode operator.
	(op = '-' and: [ (self hasOperatorFunctionNamed: 'unary-' arity: 1) not ]) ifTrue: [
		^ builder fsub: (LLVMValue f64: 0.0) and: operandVal ].
	targetSym := self
		             resolveCalleeFor: 'unary' , op
		             arity: 1
		             at: aNode location.
	^ builder
		  call: targetSym
		  returnType: LLVMType double
		  args: { operandVal }
		  name: 'unop'
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitVarInExprNode: aNode [

	| savedBindings |
	savedBindings := OrderedCollection new: aNode bindings size.
	^ [
		  aNode bindings do: [ :assoc |
			  | initVal initLoc |
			  initVal := assoc value
				             ifNotNil: [ :initNode | self emitExpr: initNode ]
				             ifNil: [ LLVMValue f64: 0.0 ].
			  initLoc := (assoc value ifNotNil: [ :initNode | initNode location ])
				             ifNil: [ aNode location ].
			  self
				  pushScopedAllocaNamed: assoc key
				  initialValue: initVal
				  at: initLoc
				  onto: savedBindings ].
		  self emitExpr: aNode bodyExpr ]
		  ensure: [ self restoreScopedBindingsFrom: savedBindings ]
]

{ #category : 'visiting' }
KaleidoscopeCodegen >> visitVariableExprNode: aNode [

	| slot |
	slot := namedValues at: aNode name ifAbsent: [
		        KaleidoscopeCodegenError
			        signal: 'Unknown variable name: ' , aNode name
			        at: aNode location ].
	^ builder
		  load: LLVMType double
		  from: slot
		  align: 8
		  name: aNode name
]
