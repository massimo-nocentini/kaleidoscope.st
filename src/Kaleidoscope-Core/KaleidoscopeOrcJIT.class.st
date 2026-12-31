"
I compile and invoke Kaleidoscope LLVM IR execution modules on `pharo-vm`'s embedded LLVM 23 ORC JIT (`LLVMOrcEngine`) using ABI v3 direct primitive unit invocation (`compilePrimitiveIR:symbol:name:optLevel:` + `invokePrimitiveUnit:with:` + deterministic `retireCodeUnit:`).
"
Class {
	#name : 'KaleidoscopeOrcJIT',
	#superclass : 'Object',
	#instVars : [
		'engine'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'private' }
KaleidoscopeOrcJIT >> appendIOCapturePrimitiveWrapperToModule: anLLVMModule capacity: capInt [

	| fn entryBlk runBlk copyCondBlk copyBodyBlk finishBlk failBlk b hdrLenSlot kindsLenSlot dataLenSlot argc res dataOop kindsOop hdrOop hdrPtr kindsPtr dataPtr hdrNull kindsNull dataNull hdrLen kindsLen dataLen badPtrs badLens evCount bits64 evCountPtr stored idxSlot iVal cond kSrc kDst kVal dSrc dDst dVal trueOop |
	self declarePrimitiveRuntimeHelpersOn: anLLVMModule.
	anLLVMModule
		declareFunction: 'llvm.umin.i64'
		returnType: LLVMType i64
		paramTypes: {
				LLVMType i64.
				LLVMType i64 }.

	fn := anLLVMModule
		      defineFunction: '__kal_prim_entry'
		      returnType: LLVMType void
		      paramTypes: #(  )
		      paramNames: #(  ).
	entryBlk := fn appendBlock: 'entry'.
	runBlk := fn appendBlock: 'run'.
	copyCondBlk := fn appendBlock: 'copy.cond'.
	copyBodyBlk := fn appendBlock: 'copy.body'.
	finishBlk := fn appendBlock: 'finish'.
	failBlk := fn appendBlock: 'fail'.

	b := LLVMIRBuilder new
		     positionAtEnd: entryBlk;
		     yourself.
	hdrLenSlot := b entryAlloca: LLVMType i64 name: 'hdr_len' align: 8.
	kindsLenSlot := b entryAlloca: LLVMType i64 name: 'kinds_len' align: 8.
	dataLenSlot := b entryAlloca: LLVMType i64 name: 'data_len' align: 8.
	idxSlot := b entryAlloca: LLVMType i64 name: 'copy_idx' align: 8.

	argc := b
		        call: 'llvmir_prim_arg_count'
		        returnType: LLVMType i64
		        args: #(  ).
	b
		condBr: (b icmp: #eq lhs: argc rhs: (LLVMValue i64: 4))
		then: runBlk
		else: failBlk.

	b positionAtEnd: runBlk.
	self emitResetExecutionGuardsWithBuilder: b.
	b
		store: (LLVMValue i64: 0)
		to: (LLVMValue global: '__kal_ev_count' type: LLVMType ptr)
		align: 8.
	"M3: execute Kaleidoscope and extern calls BEFORE fetching any Spur ByteArray pointers"
	res := b
		       call: (KaleidoscopeCodegen mangledUserFunctionName: '__anon_expr')
		       returnType: LLVMType double
		       args: #(  )
		       name: 'kal_res'.

	dataOop := b
		           call: 'llvmir_prim_stack_value'
		           returnType: LLVMType i64
		           args: { (LLVMValue i64: 0) }.
	kindsOop := b
		            call: 'llvmir_prim_stack_value'
		            returnType: LLVMType i64
		            args: { (LLVMValue i64: 1) }.
	hdrOop := b
		          call: 'llvmir_prim_stack_value'
		          returnType: LLVMType i64
		          args: { (LLVMValue i64: 2) }.
	b store: (LLVMValue i64: 0) to: hdrLenSlot align: 8.
	b store: (LLVMValue i64: 0) to: kindsLenSlot align: 8.
	b store: (LLVMValue i64: 0) to: dataLenSlot align: 8.
	hdrPtr := b
		          call: 'llvmir_prim_writable_bytes_data'
		          returnType: LLVMType ptr
		          args: { hdrOop. hdrLenSlot }.
	kindsPtr := b
		            call: 'llvmir_prim_writable_bytes_data'
		            returnType: LLVMType ptr
		            args: { kindsOop. kindsLenSlot }.
	dataPtr := b
		           call: 'llvmir_prim_writable_bytes_data'
		           returnType: LLVMType ptr
		           args: { dataOop. dataLenSlot }.
	hdrNull := b icmp: #eq lhs: hdrPtr rhs: LLVMValue nullPtr.
	kindsNull := b icmp: #eq lhs: kindsPtr rhs: LLVMValue nullPtr.
	dataNull := b icmp: #eq lhs: dataPtr rhs: LLVMValue nullPtr.
	badPtrs := b or: (b or: hdrNull and: kindsNull) and: dataNull.

	hdrLen := b load: LLVMType i64 from: hdrLenSlot align: 8.
	kindsLen := b load: LLVMType i64 from: kindsLenSlot align: 8.
	dataLen := b load: LLVMType i64 from: dataLenSlot align: 8.
	badLens := b
		           or: (b
				            or: (b icmp: #slt lhs: hdrLen rhs: (LLVMValue i64: 24))
				            and: (b icmp: #slt lhs: kindsLen rhs: (LLVMValue i64: (capInt max: 1))))
		           and: (b icmp: #slt lhs: dataLen rhs: (LLVMValue i64: ((capInt max: 1) * 8))).

	b
		condBr: (b or: badPtrs and: badLens)
		then: failBlk
		else: (fn appendBlock: 'write_hdr').

	b positionAtEnd: fn blocks last.
	bits64 := b bitcast: res to: LLVMType i64.
	b store: bits64 to: hdrPtr align: 8.
	self emitWriteTrapHeaderTo: hdrPtr withBuilder: b.
	evCount := b
		           load: LLVMType i64
		           from: (LLVMValue global: '__kal_ev_count' type: LLVMType ptr)
		           align: 8.
	evCountPtr := b gepTyped: LLVMType i64 ptr: hdrPtr index: 2.
	b store: evCount to: evCountPtr align: 8.
	stored := b
		          call: 'llvm.umin.i64'
		          returnType: LLVMType i64
		          args: {
				          evCount.
				          (LLVMValue i64: capInt) }.
	b store: (LLVMValue i64: 0) to: idxSlot align: 8.
	b br: copyCondBlk.

	b positionAtEnd: copyCondBlk.
	iVal := b load: LLVMType i64 from: idxSlot align: 8.
	cond := b icmp: #ult lhs: iVal rhs: stored.
	b condBr: cond then: copyBodyBlk else: finishBlk.

	b positionAtEnd: copyBodyBlk.
	kSrc := b
		        gepTyped: LLVMType i8
		        ptr: (LLVMValue global: '__kal_ev_kinds' type: LLVMType ptr)
		        index: iVal.
	kVal := b load: LLVMType i8 from: kSrc align: 1.
	kDst := b gepTyped: LLVMType i8 ptr: kindsPtr index: iVal.
	b store: kVal to: kDst align: 1.

	dSrc := b
		        gepTyped: LLVMType i64
		        ptr: (LLVMValue global: '__kal_ev_data' type: LLVMType ptr)
		        index: iVal.
	dVal := b load: LLVMType i64 from: dSrc align: 8.
	dDst := b gepTyped: LLVMType i64 ptr: dataPtr index: iVal.
	b store: dVal to: dDst align: 8.
	b store: (b add: iVal and: (LLVMValue i64: 1)) to: idxSlot align: 8.
	b br: copyCondBlk.

	b positionAtEnd: finishBlk.
	trueOop := b
		           call: 'llvmir_prim_true_obj'
		           returnType: LLVMType i64
		           args: #(  ).
	b
		call: 'llvmir_prim_pop_then_push'
		returnType: LLVMType void
		args: {
				(LLVMValue i64: 5).
				trueOop }.
	b retVoid.

	b positionAtEnd: failBlk.
	b
		call: 'llvmir_prim_fail_for'
		returnType: LLVMType void
		args: { (LLVMValue i64: 3) }.
	b retVoid
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> appendPrimitiveWrapperToModule: anLLVMModule [

	| fn entryBlk failBlk okBlk writeBlk b argc cond res hdrOop lenSlot hdrPtr hdrNull hdrLen lenBad bits64 trueOop |
	self declarePrimitiveRuntimeHelpersOn: anLLVMModule.

	fn := anLLVMModule
		      defineFunction: '__kal_prim_entry'
		      returnType: LLVMType void
		      paramTypes: #(  )
		      paramNames: #(  ).
	entryBlk := fn appendBlock: 'entry'.
	okBlk := fn appendBlock: 'run'.
	writeBlk := fn appendBlock: 'write_out'.
	failBlk := fn appendBlock: 'fail'.
	b := LLVMIRBuilder new
		     positionAtEnd: entryBlk;
		     yourself.
	lenSlot := b entryAlloca: LLVMType i64 name: 'hdr_len' align: 8.
	argc := b
		        call: 'llvmir_prim_arg_count'
		        returnType: LLVMType i64
		        args: #(  ).
	cond := b icmp: #eq lhs: argc rhs: (LLVMValue i64: 2).
	b condBr: cond then: okBlk else: failBlk.

	b positionAtEnd: okBlk.
	self emitResetExecutionGuardsWithBuilder: b.
	"M3: execute Kaleidoscope and extern calls BEFORE fetching any Spur ByteArray pointer"
	res := b
		       call: (KaleidoscopeCodegen mangledUserFunctionName: '__anon_expr')
		       returnType: LLVMType double
		       args: #(  )
		       name: 'kal_res'.
	hdrOop := b
		          call: 'llvmir_prim_stack_value'
		          returnType: LLVMType i64
		          args: { (LLVMValue i64: 0) }.
	b store: (LLVMValue i64: 0) to: lenSlot align: 8.
	hdrPtr := b
		          call: 'llvmir_prim_writable_bytes_data'
		          returnType: LLVMType ptr
		          args: {
				          hdrOop.
				          lenSlot }.
	hdrNull := b icmp: #eq lhs: hdrPtr rhs: LLVMValue nullPtr.
	hdrLen := b load: LLVMType i64 from: lenSlot align: 8.
	lenBad := b icmp: #slt lhs: hdrLen rhs: (LLVMValue i64: 24).
	b
		condBr: (b or: hdrNull and: lenBad)
		then: failBlk
		else: writeBlk.

	b positionAtEnd: writeBlk.
	bits64 := b bitcast: res to: LLVMType i64.
	b store: bits64 to: hdrPtr align: 8.
	self emitWriteTrapHeaderTo: hdrPtr withBuilder: b.
	trueOop := b
		           call: 'llvmir_prim_true_obj'
		           returnType: LLVMType i64
		           args: #(  ).
	b
		call: 'llvmir_prim_pop_then_push'
		returnType: LLVMType void
		args: {
				(LLVMValue i64: 3).
				trueOop }.
	b retVoid.

	b positionAtEnd: failBlk.
	b
		call: 'llvmir_prim_fail_for'
		returnType: LLVMType void
		args: { (LLVMValue i64: 3) }.
	b retVoid
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> checkExecutionTrapCode: trapCode maxCallDepth: maxDepth maxLoopSteps: maxSteps [

	^ self
		  checkExecutionTrapCode: trapCode
		  maxCallDepth: maxDepth
		  maxLoopSteps: maxSteps
		  maxTileSteps: nil
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> checkExecutionTrapCode: trapCode maxCallDepth: maxDepth maxLoopSteps: maxSteps maxTileSteps: maxTile [

	^ self
		  checkExecutionTrapCode: trapCode
		  maxCallDepth: maxDepth
		  maxLoopSteps: maxSteps
		  maxTileSteps: maxTile
		  maxStackBytes: 1048576
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> checkExecutionTrapCode: trapCode maxCallDepth: maxDepth maxLoopSteps: maxSteps maxTileSteps: maxTile maxStackBytes: maxStack [

	trapCode = 1 ifTrue: [
		KaleidoscopeExecutionLimitError
			signalLimitKind: #callDepth
			limit: maxDepth ].
	trapCode = 2 ifTrue: [
		KaleidoscopeExecutionLimitError
			signalLimitKind: #loopBudget
			limit: maxSteps ].
	trapCode = 3 ifTrue: [
		KaleidoscopeExecutionLimitError
			signalLimitKind: #loopBudget
			limit: (maxTile ifNil: [ maxSteps ]) ].
	trapCode = 4 ifTrue: [
		KaleidoscopeExecutionLimitError
			signalStackBytesLimit: (maxStack ifNil: [ 1048576 ]) ]
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> declarePrimitiveRuntimeHelpersOn: anLLVMModule [

	anLLVMModule
		declareFunction: 'llvmir_prim_arg_count'
		returnType: LLVMType i64
		paramTypes: #(  ).
	anLLVMModule
		declareFunction: 'llvmir_prim_stack_value'
		returnType: LLVMType i64
		paramTypes: { LLVMType i64 }.
	anLLVMModule
		declareFunction: 'llvmir_prim_writable_bytes_data'
		returnType: LLVMType ptr
		paramTypes: {
				LLVMType i64.
				LLVMType ptr }.
	anLLVMModule
		declareFunction: 'llvmir_prim_true_obj'
		returnType: LLVMType i64
		paramTypes: #(  ).
	anLLVMModule
		declareFunction: 'llvmir_prim_pop_then_push'
		returnType: LLVMType void
		paramTypes: {
				LLVMType i64.
				LLVMType i64 }.
	anLLVMModule
		declareFunction: 'llvmir_prim_fail_for'
		returnType: LLVMType void
		paramTypes: { LLVMType i64 }
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> defineIOCaptureHelperNamed: fnName kindCode: kindByte valueBlock: aTwoArgBlock inModule: anLLVMModule capacity: capInt [

	| fn entryBlk storeBlk doneBlk b val64 idx nxt ok kptr dptr |
	fn := anLLVMModule
		      defineFunction: fnName
		      returnType: LLVMType double
		      paramTypes: { LLVMType double }
		      paramNames: #( 'x' ).
	fn linkage: 'internal'.
	entryBlk := fn appendBlock: 'entry'.
	storeBlk := fn appendBlock: 'store_ev'.
	doneBlk := fn appendBlock: 'done'.
	b := LLVMIRBuilder new positionAtEnd: entryBlk; yourself.
	val64 := aTwoArgBlock value: b value: (fn argumentAt: 1).
	idx := b
		       load: LLVMType i64
		       from: (LLVMValue global: '__kal_ev_count' type: LLVMType ptr)
		       align: 8.
	nxt := b add: idx and: (LLVMValue i64: 1).
	b
		store: nxt
		to: (LLVMValue global: '__kal_ev_count' type: LLVMType ptr)
		align: 8.
	ok := b icmp: #ult lhs: idx rhs: (LLVMValue i64: capInt).
	b condBr: ok then: storeBlk else: doneBlk.

	b positionAtEnd: storeBlk.
	kptr := b
		        gepTyped: LLVMType i8
		        ptr: (LLVMValue global: '__kal_ev_kinds' type: LLVMType ptr)
		        index: idx.
	b store: (LLVMValue i8: kindByte) to: kptr align: 1.
	dptr := b
		        gepTyped: LLVMType i64
		        ptr: (LLVMValue global: '__kal_ev_data' type: LLVMType ptr)
		        index: idx.
	b store: val64 to: dptr align: 8.
	b br: doneBlk.

	b positionAtEnd: doneBlk.
	b ret: (LLVMValue f64: 0.0)
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> defineIOCaptureRuntimeInModule: anLLVMModule capacity: capInt [

	| maxCap |
	maxCap := KaleidoscopeOutputBuffer maxNativeCapacity.
	anLLVMModule addRawGlobalLine: '@__kal_ev_count = internal global i64 0, align 8'.
	anLLVMModule addRawGlobalLine:
		'@__kal_ev_kinds = internal global [' , maxCap asString , ' x i8] zeroinitializer, align 16'.
	anLLVMModule addRawGlobalLine:
		'@__kal_ev_data = internal global [' , maxCap asString , ' x i64] zeroinitializer, align 16'.
	anLLVMModule
		declareFunction: 'llvm.fptosi.sat.i32.f64'
		returnType: LLVMType i32
		paramTypes: { LLVMType double }.

	self
		defineIOCaptureHelperNamed: 'kal.rt.putchard'
		kindCode: 1
		valueBlock: [ :pb :arg |
			| sat b32 |
			sat := pb
				       call: 'llvm.fptosi.sat.i32.f64'
				       returnType: LLVMType i32
				       args: { arg }.
			b32 := pb and: sat and: (LLVMValue i32: 255).
			pb zext: b32 to: LLVMType i64 ]
		inModule: anLLVMModule
		capacity: capInt.
	self
		defineIOCaptureHelperNamed: 'kal.rt.printd'
		kindCode: 2
		valueBlock: [ :rb :arg | rb bitcast: arg to: LLVMType i64 ]
		inModule: anLLVMModule
		capacity: capInt
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> emitResetExecutionGuardsWithBuilder: aBuilder [

	| spBaseSlot spBaseInt |
	spBaseSlot := aBuilder entryAlloca: LLVMType i8 name: '__sp_base_alloca' align: 8.
	spBaseInt := aBuilder ptrToInt: spBaseSlot type: LLVMType i64.
	aBuilder
		store: spBaseInt
		to: (LLVMValue global: '__kal_stack_base' type: LLVMType ptr)
		align: 8.
	self emitResetPerCallCountersWithBuilder: aBuilder.
	aBuilder
		store: (LLVMValue i64: 0)
		to: (LLVMValue global: '__kal_tile_steps' type: LLVMType ptr)
		align: 8.
	aBuilder
		store: (LLVMValue i32: 0)
		to: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
		align: 4
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> emitResetPerCallCountersWithBuilder: aBuilder [

	aBuilder
		store: (LLVMValue i64: 0)
		to: (LLVMValue global: '__kal_depth' type: LLVMType ptr)
		align: 8.
	aBuilder
		store: (LLVMValue i64: 0)
		to: (LLVMValue global: '__kal_steps' type: LLVMType ptr)
		align: 8
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> emitWriteTrapHeaderTo: hdrPtr withBuilder: aBuilder [

	| trap32 trap64 trapPtr |
	trap32 := aBuilder
		          load: LLVMType i32
		          from: (LLVMValue global: '__kal_trap' type: LLVMType ptr)
		          align: 4.
	trap64 := aBuilder sext: trap32 to: LLVMType i64.
	trapPtr := aBuilder gepTyped: LLVMType i64 ptr: hdrPtr index: 1.
	aBuilder store: trap64 to: trapPtr align: 8
]

{ #category : 'finalization' }
KaleidoscopeOrcJIT >> dispose [

	^ self
]

{ #category : 'accessing' }
KaleidoscopeOrcJIT >> engine [

	^ engine ifNil: [ engine := LLVMOrcEngine default ]
]

{ #category : 'accessing' }
KaleidoscopeOrcJIT >> engine: anLLVMOrcEngine [

	engine := anLLVMOrcEngine
]

{ #category : 'testing' }
KaleidoscopeOrcJIT >> isExecutionAvailable [

	| eng |
	eng := self engine.
	^ eng notNil and: [
		  eng isAvailable and: [
			  ((eng respondsTo: #isOrcDisabledByEnvironment) not or: [
				   eng isOrcDisabledByEnvironment not ]) and: [
				  (eng respondsTo: #isInvokePrimitiveUnitSupported) and: [
					  eng isInvokePrimitiveUnitSupported ] ] ] ]
]

{ #category : 'private' }
KaleidoscopeOrcJIT >> ensureEngineReady [

	| eng |
	eng := self engine.
	(eng notNil and: [ eng isAvailable ]) ifFalse: [
		KaleidoscopeCodegenError
			signal: 'LLVMOrcPlugin is not available on this VM; select backend #interpreter or #auto'
			at: nil ].
	((eng respondsTo: #isInvokePrimitiveUnitSupported) and: [
		 eng isInvokePrimitiveUnitSupported ]) ifFalse: [
		KaleidoscopeCodegenError
			signal: 'LLVMOrcPlugin on this VM lacks primitiveInvokePrimitiveUnit (ABI v3+); select backend #interpreter or #auto'
			at: nil ].
	eng isEnabled ifFalse: [ eng enable ].
	^ eng
]

{ #category : 'evaluating' }
KaleidoscopeOrcJIT >> evaluateAnonymousNodes: anonFunctionNodes definitions: aDefinitionsDict externals: anExternalsDict customExternalSymbols: aCustomSymsSet optLevel: anOptLevel maxOutputEvents: maxOutEvents maxCallDepth: maxDepth maxLoopSteps: maxSteps into: anEvalResult [

	^ self
		  evaluateAnonymousNodes: anonFunctionNodes
		  definitions: aDefinitionsDict
		  externals: anExternalsDict
		  customExternalSymbols: aCustomSymsSet
		  optLevel: anOptLevel
		  maxOutputEvents: maxOutEvents
		  maxCallDepth: maxDepth
		  maxLoopSteps: maxSteps
		  maxStackBytes: 1048576
		  into: anEvalResult
]

{ #category : 'evaluating' }
KaleidoscopeOrcJIT >> evaluateAnonymousNodes: anonFunctionNodes definitions: aDefinitionsDict externals: anExternalsDict customExternalSymbols: aCustomSymsSet optLevel: anOptLevel maxOutputEvents: maxOutEvents maxCallDepth: maxDepth maxLoopSteps: maxSteps maxStackBytes: maxStack into: anEvalResult [

	^ self
		  evaluateAnonymousNodes: anonFunctionNodes
		  definitions: aDefinitionsDict
		  externals: anExternalsDict
		  customExternalSymbols: aCustomSymsSet
		  optLevel: anOptLevel
		  maxOutputEvents: maxOutEvents
		  maxCallDepth: maxDepth
		  maxLoopSteps: maxSteps
		  maxStackBytes: maxStack
		  nativeInvokeWrapper: nil
		  into: anEvalResult
]

{ #category : 'evaluating' }
KaleidoscopeOrcJIT >> evaluateAnonymousNodes: anonFunctionNodes definitions: aDefinitionsDict externals: anExternalsDict customExternalSymbols: aCustomSymsSet optLevel: anOptLevel maxOutputEvents: maxOutEvents maxCallDepth: maxDepth maxLoopSteps: maxSteps maxStackBytes: maxStack nativeInvokeWrapper: aNativeInvokeWrapper into: anEvalResult [

	^ self
		  evaluateAnonymousNodes: anonFunctionNodes
		  definitions: aDefinitionsDict
		  externals: anExternalsDict
		  customExternalSymbols: aCustomSymsSet
		  optLevel: anOptLevel
		  maxOutputEvents: maxOutEvents
		  maxCallDepth: maxDepth
		  maxLoopSteps: maxSteps
		  maxStackBytes: maxStack
		  debugInfo: false
		  sourceFilename: 'kaleidoscope.ks'
		  sourceDirectory: '.'
		  nativeInvokeWrapper: aNativeInvokeWrapper
		  into: anEvalResult
]

{ #category : 'evaluating' }
KaleidoscopeOrcJIT >> evaluateAnonymousNodes: anonFunctionNodes definitions: aDefinitionsDict externals: anExternalsDict customExternalSymbols: aCustomSymsSet optLevel: anOptLevel maxOutputEvents: maxOutEvents maxCallDepth: maxDepth maxLoopSteps: maxSteps maxStackBytes: maxStack debugInfo: debugInfoBool sourceFilename: sourceFileString sourceDirectory: sourceDirString nativeInvokeWrapper: aNativeInvokeWrapper into: anEvalResult [

	| eng cap usesIO cg execMod execIR t0 unit t1 headerBuf kindsBuf dataBuf invokeBlock t2 outBuf |
	eng := self ensureEngineReady.
	cap := ((maxOutEvents ifNil: [ KaleidoscopeOutputBuffer maxNativeCapacity ]) max: 0)
		       min: KaleidoscopeOutputBuffer maxNativeCapacity.
	cg := KaleidoscopeCodegen new
		      definitions: aDefinitionsDict;
		      externals: anExternalsDict;
		      customExternalSymbols: aCustomSymsSet;
		      captureStandardIO: true;
		      enableRuntimeGuards: true;
		      maxCallDepth: maxDepth;
		      maxLoopSteps: maxSteps;
		      maxStackBytes: maxStack;
		      reachableOnly: true;
		      functionLinkage: 'internal';
		      debugInfo: debugInfoBool == true;
		      sourceFilename: sourceFileString;
		      sourceDirectory: sourceDirString;
		      isOptimized: anOptLevel > 0;
		      yourself.
	usesIO := cg usesCapturedStandardIOForNodes: anonFunctionNodes.
	usesIO ifTrue: [
		cg prepopulateHook: [ :mod :gen |
			self defineIOCaptureRuntimeInModule: mod capacity: cap ] ].
	execMod := cg emitModuleForNodes: anonFunctionNodes.
	usesIO
		ifTrue: [ self appendIOCapturePrimitiveWrapperToModule: execMod capacity: cap ]
		ifFalse: [ self appendPrimitiveWrapperToModule: execMod ].
	execIR := execMod printIR.
	anEvalResult executionIRString: execIR.

	headerBuf := ByteArray new: 24.
	usesIO ifTrue: [
		kindsBuf := ByteArray new: (cap max: 1).
		dataBuf := ByteArray new: (cap max: 1) * 8 ].
	t0 := Time microsecondClockValue.
	unit := eng
		        compilePrimitiveIR: execIR
		        symbol: '__kal_prim_entry'
		        name: 'kaleidoscope_eval'
		        optLevel: anOptLevel.
	t1 := Time microsecondClockValue.
	[
		invokeBlock := [
			               usesIO
				               ifTrue: [
					               eng
						               invokePrimitiveUnit: unit
						               with: headerBuf
						               with: kindsBuf
						               with: dataBuf ]
				               ifFalse: [ eng invokePrimitiveUnit: unit with: headerBuf ] ].
		aNativeInvokeWrapper
			ifNil: [ invokeBlock value ]
			ifNotNil: [ aNativeInvokeWrapper value: invokeBlock ].
		t2 := Time microsecondClockValue ]
		ensure: [ [ eng retireCodeUnit: unit ] on: Error do: [ :ignore | ] ].

	self
		checkExecutionTrapCode: (headerBuf unsignedLongLongAt: 9)
		maxCallDepth: maxDepth
		maxLoopSteps: maxSteps
		maxTileSteps: nil
		maxStackBytes: maxStack.

	anEvalResult
		compileMicroseconds: (t1 - t0 max: 0);
		runMicroseconds: (t2 - t1 max: 0);
		value: (headerBuf doubleAt: 1).
	usesIO ifTrue: [
		outBuf := KaleidoscopeOutputBuffer
			          decodeFromTotalCount: (headerBuf unsignedLongLongAt: 17)
			          capacity: cap
			          kindsBytes: kindsBuf
			          dataBytes: dataBuf.
		anEvalResult
			output: outBuf outputString;
			storedOutputEventCount: outBuf storedEventCount;
			truncatedOutputCount: outBuf truncatedCount ].
	^ anEvalResult
]
