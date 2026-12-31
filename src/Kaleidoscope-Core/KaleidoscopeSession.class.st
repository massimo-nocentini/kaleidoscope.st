"
I manage an interactive Kaleidoscope evaluation session across Chapters 1–7, maintaining function definitions, `extern` prototypes, user-defined operator precedences, optimization level (`-O0..-O3`), execution backend (`#auto`, `#orc`, `#interpreter`), custom external symbols, and loaded shared libraries.
"
Class {
	#name : 'KaleidoscopeSession',
	#superclass : 'Object',
	#instVars : [
		'parser',
		'definitions',
		'externals',
		'customExternalSymbols',
		'loadedLibraries',
		'nativeSymbolsSession',
		'finalizerRegistered',
		'backend',
		'optimizationLevel',
		'maxOutputEvents',
		'maxCallDepth',
		'maxLoopSteps',
		'maxStackBytes',
		'debugInfo',
		'sourceFilename',
		'sourceDirectory',
		'ownerToken',
		'orcJIT',
		'mutex',
		'evaluatingInterpreterProcess',
		'nativeInvokeDepth'
	],
	#classVars : [
		'CustomSymbolOwners',
		'CustomSymbolOwnersMutex',
		'CustomSymbolOwnersSession'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'testing' }
KaleidoscopeSession class >> isOrcExecutionAvailable [

	^ KaleidoscopeOrcJIT new isExecutionAvailable
]

{ #category : 'private' }
KaleidoscopeSession class >> critical: aMutex rethrowingErrorsOutsideDo: aBlock [

	| result capturedError |
	capturedError := nil.
	aMutex critical: [
		[ result := aBlock value ]
			on: Error
			do: [ :ex |
				capturedError := ex.
				nil ] ].
	capturedError ifNotNil: [
		capturedError privHandlerContext: nil.
		^ capturedError signal ].
	^ result
]

{ #category : 'private' }
KaleidoscopeSession class >> customSymbolOwnersMutex [

	^ CustomSymbolOwnersMutex ifNil: [ CustomSymbolOwnersMutex := Mutex new ]
]

{ #category : 'private' }
KaleidoscopeSession class >> ensureCustomSymbolOwnersCurrent [

	CustomSymbolOwners ifNil: [ CustomSymbolOwners := Dictionary new ].
	CustomSymbolOwnersSession == Smalltalk session ifTrue: [ ^ self ].
	CustomSymbolOwners removeAll.
	CustomSymbolOwnersSession := Smalltalk session
]

{ #category : 'private' }
KaleidoscopeSession class >> integerAddressForExternalSymbolAddress: addrObj [

	addrObj isNil ifTrue: [ ^ 0 ].
	addrObj isInteger ifTrue: [ ^ addrObj ].
	((addrObj isKindOf: ByteArray) and: [ addrObj size = 8 ]) ifTrue: [
		^ addrObj unsignedLongLongAt: 1 ].
	^ addrObj
]

{ #category : 'external symbols' }
KaleidoscopeSession class >> registerOwnedExternalSymbol: symString address: addrObj ownerToken: anOwnerToken onEngine: anOrcEngine [

	^ self
		  critical: self customSymbolOwnersMutex
		  rethrowingErrorsOutsideDo: [
			  | res intAddr entries |
			  self ensureCustomSymbolOwnersCurrent.
			  res := anOrcEngine registerExternalSymbol: symString address: addrObj.
			  intAddr := self integerAddressForExternalSymbolAddress: addrObj.
			  entries := CustomSymbolOwners
				             at: symString
				             ifAbsentPut: [ OrderedCollection new ].
			  entries removeAllSuchThat: [ :pair | pair first == anOwnerToken ].
			  entries addLast: { anOwnerToken. intAddr }.
			  res ]
]

{ #category : 'external symbols' }
KaleidoscopeSession class >> unregisterOwnedExternalSymbol: symString ownerToken: anOwnerToken onEngine: anOrcEngine [

	^ self
		  critical: self customSymbolOwnersMutex
		  rethrowingErrorsOutsideDo: [
			  | entries wasTop |
			  self ensureCustomSymbolOwnersCurrent.
			  entries := CustomSymbolOwners at: symString ifAbsent: [ nil ].
			  entries
				  ifNil: [ true ]
				  ifNotNil: [
					  wasTop := entries isNotEmpty and: [ entries last first == anOwnerToken ].
					  entries removeAllSuchThat: [ :pair | pair first == anOwnerToken ].
					  entries isEmpty
						  ifTrue: [
							  CustomSymbolOwners removeKey: symString ifAbsent: [ ].
							  (anOrcEngine notNil and: [ anOrcEngine isAvailable ])
								  ifTrue: [ anOrcEngine unregisterExternalSymbol: symString ]
								  ifFalse: [ true ] ]
						  ifFalse: [
							  (wasTop and: [ anOrcEngine notNil and: [ anOrcEngine isAvailable ] ])
								  ifTrue: [
									  anOrcEngine
										  registerExternalSymbol: symString
										  address: entries last second ]
								  ifFalse: [ true ] ] ] ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> backend [

	^ backend
]

{ #category : 'accessing' }
KaleidoscopeSession >> backend: aBackendSymbol [

	(#( #auto #orc #interpreter ) includes: aBackendSymbol) ifFalse: [
		self error: 'Unsupported Kaleidoscope backend: ' , aBackendSymbol printString ].
	self withSessionLock: [ backend := aBackendSymbol ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> binaryPrecedence [

	^ self withSessionLock: [ parser binaryPrecedence copy ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> customExternalSymbols [

	^ self withSessionLock: [
		  self ensureNativeSessionCurrent.
		  customExternalSymbols asArray sorted ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> definitions [

	^ self withSessionLock: [ definitions copy ]
]

{ #category : 'private' }
KaleidoscopeSession >> checkNotReEntrant [

	(nativeInvokeDepth > 0 or: [
		 evaluatingInterpreterProcess == Processor activeProcess ]) ifTrue: [
		KaleidoscopeCodegenError
			signal: 'Re-entrant evaluation or mutation on the same KaleidoscopeSession is not permitted'
			at: nil ]
]

{ #category : 'private' }
KaleidoscopeSession >> withInterpreterEvaluationDo: aBlock [

	| prev |
	prev := evaluatingInterpreterProcess.
	evaluatingInterpreterProcess := Processor activeProcess.
	^ aBlock ensure: [ evaluatingInterpreterProcess := prev ]
]

{ #category : 'private' }
KaleidoscopeSession >> withNativeInvokeDo: aBlock [

	nativeInvokeDepth := nativeInvokeDepth + 1.
	^ aBlock ensure: [ nativeInvokeDepth := nativeInvokeDepth - 1 ]
]

{ #category : 'private' }
KaleidoscopeSession >> withSessionLock: aBlock [

	self checkNotReEntrant.
	^ self class critical: mutex rethrowingErrorsOutsideDo: aBlock
]

{ #category : 'finalization' }
KaleidoscopeSession >> dispose [

	self withSessionLock: [
		[ FinalizationRegistry default remove: self ifAbsent: [ ] ]
			on: Error
			do: [ :ignore | ].
		finalizerRegistered := false.
		self newFinalizer finalize.
		parser := KaleidoscopeParser new.
		definitions removeAll.
		externals removeAll.
		loadedLibraries removeAll ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> effectiveBackend [

	backend == #orc ifTrue: [ ^ #orc ].
	backend == #interpreter ifTrue: [ ^ #interpreter ].
	^ self isOrcExecutionAvailable
		  ifTrue: [ #orc ]
		  ifFalse: [ #interpreter ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> engine [

	^ orcJIT engine
]

{ #category : 'accessing' }
KaleidoscopeSession >> engine: anLLVMOrcEngine [

	self withSessionLock: [ orcJIT engine: anLLVMOrcEngine ]
]

{ #category : 'private' }
KaleidoscopeSession >> ensureOrcEngineReady [

	^ orcJIT ensureEngineReady
]

{ #category : 'testing' }
KaleidoscopeSession >> isOrcExecutionAvailable [

	^ orcJIT isExecutionAvailable
]

{ #category : 'private' }
KaleidoscopeSession >> ensureNativeSessionCurrent [

	nativeSymbolsSession ifNil: [
		nativeSymbolsSession := ValueHolder new contents: nil ].
	nativeSymbolsSession contents == Smalltalk session ifTrue: [ ^ self ].
	customExternalSymbols removeAll.
	loadedLibraries removeAll.
	nativeSymbolsSession contents: Smalltalk session
]

{ #category : 'evaluating' }
KaleidoscopeSession >> evaluate: aSourceString [

	^ self withSessionLock: [
		  self ensureNativeSessionCurrent.
		  self evaluateUnlocked: aSourceString ]
]

{ #category : 'private' }
KaleidoscopeSession >> evaluateSingleTopLevelNode: anAnonNode onBackend: effBackend remainingOutputBudget: remainingBudget [

	| stepResult t0 outBuf interp v t1 |
	self newCleanCodegen emitModuleForNodes: { anAnonNode }.
	stepResult := KaleidoscopeEvalResult new.
	effBackend == #orc
		ifTrue: [
			orcJIT
				evaluateAnonymousNodes: { anAnonNode }
				definitions: definitions
				externals: externals
				customExternalSymbols: customExternalSymbols
				optLevel: optimizationLevel
				maxOutputEvents: remainingBudget
				maxCallDepth: self maxCallDepth
				maxLoopSteps: self maxLoopSteps
				maxStackBytes: self maxStackBytes
				debugInfo: self debugInfo
				sourceFilename: self sourceFilename
				sourceDirectory: self sourceDirectory
				nativeInvokeWrapper: [ :invokeBlock | self withNativeInvokeDo: invokeBlock ]
				into: stepResult ]
		ifFalse: [
			t0 := Time microsecondClockValue.
			outBuf := KaleidoscopeOutputBuffer capacity: remainingBudget.
			interp := KaleidoscopeInterpreter new
				          definitions: definitions;
				          externals: externals;
				          customExternalSymbols: customExternalSymbols;
				          outputBuffer: outBuf;
				          maxCallDepth: self maxCallDepth;
				          maxLoopSteps: self maxLoopSteps;
				          yourself.
			v := self withInterpreterEvaluationDo: [
				     interp evaluateAnonymousNodes: { anAnonNode } ].
			t1 := Time microsecondClockValue.
			stepResult
				value: v;
				output: outBuf outputString;
				storedOutputEventCount: outBuf storedEventCount;
				truncatedOutputCount: outBuf truncatedCount;
				runMicroseconds: (t1 - t0 max: 0) ].
	^ stepResult
]

{ #category : 'private' }
KaleidoscopeSession >> evaluateUnlocked: aSourceString [

	| savedPrec savedDefs savedExts alreadyRolledBack rollbackBlock nodes effBackend values outputs totalTruncated remainingOut totalCompileUs totalRunUs lastExecIR lastAnon pendingDefs cleanMod |
	savedPrec := parser binaryPrecedence copy.
	savedDefs := definitions copy.
	savedExts := externals copy.
	alreadyRolledBack := false.
	rollbackBlock := [
		                 alreadyRolledBack ifFalse: [
			                 alreadyRolledBack := true.
			                 parser binaryPrecedence: savedPrec.
			                 definitions := savedDefs.
			                 externals := savedExts ] ].
	^ [
		  [
			  nodes := parser parseScript: aSourceString.
			  effBackend := self effectiveBackend.
			  values := OrderedCollection new.
			  outputs := OrderedCollection new.
			  totalTruncated := 0.
			  remainingOut := self maxOutputEvents.
			  totalCompileUs := 0.
			  totalRunUs := 0.
			  lastExecIR := nil.
			  lastAnon := nil.
			  pendingDefs := false.
			  nodes do: [ :node |
				  node isPrototypeNode
					  ifTrue: [
						  externals at: node name put: node.
						  pendingDefs := true ]
					  ifFalse: [
						  node isAnonymous
							  ifTrue: [
								  | stepResult |
								  lastAnon := node.
								  pendingDefs := false.
								  stepResult := self
									                evaluateSingleTopLevelNode: node
									                onBackend: effBackend
									                remainingOutputBudget: remainingOut.
								  totalCompileUs := totalCompileUs + stepResult compileMicroseconds.
								  totalRunUs := totalRunUs + stepResult runMicroseconds.
								  stepResult executionIRString ifNotNil: [ :eir | lastExecIR := eir ].
								  stepResult output isNotEmpty ifTrue: [ outputs add: stepResult output ].
								  totalTruncated := totalTruncated + stepResult truncatedOutputCount.
								  remainingOut := (remainingOut - stepResult storedOutputEventCount) max: 0.
								  values add: stepResult value ]
							  ifFalse: [
								  definitions at: node name put: node.
								  pendingDefs := true ] ] ].
			  pendingDefs ifTrue: [ self newCleanCodegen emitModuleForNodes: #(  ) ].
			  cleanMod := self newCleanCodegen emitModuleForNodes:
				              (lastAnon ifNil: [ #(  ) ] ifNotNil: [ { lastAnon } ]).
			  KaleidoscopeEvalResult new
				  astNodes: nodes;
				  irString: cleanMod printIR;
				  executionIRString: lastExecIR;
				  backendUsed: effBackend;
				  optimizationLevel: optimizationLevel;
				  compileMicroseconds: totalCompileUs;
				  runMicroseconds: totalRunUs;
				  output: ('' join: outputs);
				  truncatedOutputCount: totalTruncated;
				  allValues: values asArray;
				  value: (values isEmpty ifTrue: [ nil ] ifFalse: [ values last ]);
				  yourself ]
			  on: Error
			  do: [ :ex |
				  rollbackBlock value.
				  ex pass ] ]
		  ifCurtailed: rollbackBlock
]

{ #category : 'accessing' }
KaleidoscopeSession >> externals [

	^ self withSessionLock: [ externals copy ]
]

{ #category : 'testing' }
KaleidoscopeSession >> hasCustomExternalSymbol: aSymbolNameString [

	^ self withSessionLock: [
		  self ensureNativeSessionCurrent.
		  customExternalSymbols includes: aSymbolNameString asString ]
]

{ #category : 'initialization' }
KaleidoscopeSession >> initialize [

	super initialize.
	parser := KaleidoscopeParser new.
	definitions := Dictionary new.
	externals := Dictionary new.
	customExternalSymbols := Set new.
	loadedLibraries := OrderedCollection new.
	nativeSymbolsSession := ValueHolder new contents: Smalltalk session.
	finalizerRegistered := false.
	backend := #auto.
	optimizationLevel := 2.
	maxOutputEvents := KaleidoscopeOutputBuffer maxNativeCapacity.
	maxCallDepth := 2048.
	maxLoopSteps := 10000000.
	maxStackBytes := 1048576.
	debugInfo := false.
	sourceFilename := 'kaleidoscope.ks'.
	sourceDirectory := '.'.
	ownerToken := Object new.
	orcJIT := KaleidoscopeOrcJIT new.
	mutex := Mutex new.
	evaluatingInterpreterProcess := nil.
	nativeInvokeDepth := 0
]

{ #category : 'external symbols' }
KaleidoscopeSession >> loadLibrary: aLibraryPathOrNil [

	| eng normPath res |
	^ self withSessionLock: [
		  self ensureNativeSessionCurrent.
		  eng := orcJIT ensureEngineReady.
		  normPath := aLibraryPathOrNil ifNotNil: [ :p |
			              (p isString not and: [ p respondsTo: #fullName ])
				              ifTrue: [ p fullName ]
				              ifFalse: [ p asString ] ].
		  res := eng loadLibrary: normPath.
		  (normPath notNil and: [
			   normPath isNotEmpty and: [ (loadedLibraries includes: normPath) not ] ]) ifTrue: [
			  loadedLibraries add: normPath ].
		  res ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> loadedLibraries [

	^ self withSessionLock: [
		  self ensureNativeSessionCurrent.
		  loadedLibraries asArray ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxCallDepth [

	^ maxCallDepth ifNil: [ 2048 ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxCallDepth: anInteger [

	(anInteger isInteger and: [ anInteger >= 1 ]) ifFalse: [
		self error: 'maxCallDepth must be a positive integer' ].
	self withSessionLock: [ maxCallDepth := anInteger min: 8192 ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxStackBytes [

	^ maxStackBytes ifNil: [ 1048576 ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxStackBytes: anInteger [

	(anInteger isInteger and: [ anInteger >= 1 ]) ifFalse: [
		self error: 'maxStackBytes must be a positive integer' ].
	self withSessionLock: [ maxStackBytes := anInteger min: 2097152 ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxLoopSteps [

	^ maxLoopSteps ifNil: [ 10000000 ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxLoopSteps: anInteger [

	(anInteger isInteger and: [ anInteger >= 1 ]) ifFalse: [
		self error: 'maxLoopSteps must be a positive integer' ].
	self withSessionLock: [ maxLoopSteps := anInteger ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxOutputEvents [

	^ maxOutputEvents ifNil: [ KaleidoscopeOutputBuffer maxNativeCapacity ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> maxOutputEvents: anInteger [

	self withSessionLock: [
		maxOutputEvents := ((anInteger ifNil: [ KaleidoscopeOutputBuffer maxNativeCapacity ]) max: 0)
			                   min: KaleidoscopeOutputBuffer maxNativeCapacity ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> debugInfo [

	^ debugInfo == true
]

{ #category : 'accessing' }
KaleidoscopeSession >> debugInfo: aBoolean [

	self withSessionLock: [ debugInfo := aBoolean == true ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> sourceDirectory [

	^ (sourceDirectory isNil or: [ sourceDirectory isEmpty ])
		  ifTrue: [ '.' ]
		  ifFalse: [ sourceDirectory ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> sourceDirectory: aDirectoryString [

	self withSessionLock: [
		sourceDirectory := (aDirectoryString ifNil: [ '.' ]) asString ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> sourceFilename [

	^ (sourceFilename isNil or: [ sourceFilename isEmpty ])
		  ifTrue: [ 'kaleidoscope.ks' ]
		  ifFalse: [ sourceFilename ]
]

{ #category : 'accessing' }
KaleidoscopeSession >> sourceFilename: aFilenameString [

	self withSessionLock: [
		sourceFilename := (aFilenameString ifNil: [ 'kaleidoscope.ks' ]) asString ]
]

{ #category : 'private' }
KaleidoscopeSession >> newCleanCodegen [

	^ KaleidoscopeCodegen new
		  definitions: definitions;
		  externals: externals;
		  customExternalSymbols: customExternalSymbols;
		  debugInfo: self debugInfo;
		  sourceFilename: self sourceFilename;
		  sourceDirectory: self sourceDirectory;
		  isOptimized: optimizationLevel > 0;
		  yourself
]

{ #category : 'private' }
KaleidoscopeSession >> newFinalizer [

	^ KaleidoscopeSessionFinalizer
		  orcJIT: orcJIT
		  customExternalSymbols: customExternalSymbols
		  sessionHolder: nativeSymbolsSession
		  mutex: mutex
		  ownerToken: ownerToken
]

{ #category : 'accessing' }
KaleidoscopeSession >> optimizationLevel [

	^ optimizationLevel
]

{ #category : 'accessing' }
KaleidoscopeSession >> optimizationLevel: anInteger [

	(anInteger isInteger and: [ anInteger between: 0 and: 3 ]) ifFalse: [
		self error: 'optimizationLevel must be an integer in 0..3' ].
	self withSessionLock: [ optimizationLevel := anInteger ]
]

{ #category : 'external symbols' }
KaleidoscopeSession >> registerExternalSymbol: aSymbolNameString address: anAddressIntegerOrZero [

	| eng sym res |
	^ self withSessionLock: [
		  self ensureNativeSessionCurrent.
		  eng := orcJIT ensureEngineReady.
		  sym := aSymbolNameString asString.
		  (self class integerAddressForExternalSymbolAddress: anAddressIntegerOrZero) = 0
			  ifTrue: [
				  res := self class
					         unregisterOwnedExternalSymbol: sym
					         ownerToken: ownerToken
					         onEngine: eng.
				  customExternalSymbols remove: sym ifAbsent: [ ].
				  (customExternalSymbols isEmpty and: [ finalizerRegistered == true ]) ifTrue: [
					  [ FinalizationRegistry default remove: self ifAbsent: [ ] ]
						  on: Error
						  do: [ :ignore | ].
					  finalizerRegistered := false ] ]
			  ifFalse: [
				  res := self class
					         registerOwnedExternalSymbol: sym
					         address: anAddressIntegerOrZero
					         ownerToken: ownerToken
					         onEngine: eng.
				  customExternalSymbols add: sym.
				  finalizerRegistered == true ifFalse: [
					  FinalizationRegistry default
						  add: self
						  finalizer: self newFinalizer.
					  finalizerRegistered := true ] ].
		  res ]
]

{ #category : 'initialization' }
KaleidoscopeSession >> reset [

	self withSessionLock: [
		self ensureNativeSessionCurrent.
		parser := KaleidoscopeParser new.
		definitions removeAll.
		externals removeAll ]
]

{ #category : 'querying' }
KaleidoscopeSession >> symbolSummaryRows [

	^ self withSessionLock: [
		  | rows |
		  self ensureNativeSessionCurrent.
		  rows := OrderedCollection new.
		  (definitions keys sorted) do: [ :fnName |
			  | fn proto kindLabel detail |
			  fn := definitions at: fnName.
			  proto := fn prototype.
			  kindLabel := proto isBinaryOp
				               ifTrue: [ 'binary op' ]
				               ifFalse: [ proto isUnaryOp ifTrue: [ 'unary op' ] ifFalse: [ 'def' ] ].
			  detail := '(' , (' ' join: proto argumentNames) , ')'
				            , (proto precedence
						             ifNil: [ '' ]
						             ifNotNil: [ :p | ' [prec=' , p asString , ']' ]).
			  rows add: { kindLabel. fnName. detail } ].
		  (externals keys sorted) do: [ :extName |
			  (definitions includesKey: extName) ifFalse: [
				  | proto |
				  proto := externals at: extName.
				  rows add: {
						  'extern'.
						  extName.
						  '(' , (' ' join: proto argumentNames) , ')' } ] ].
		  (customExternalSymbols asArray sorted) do: [ :sym |
			  rows add: { 'custom symbol'. sym. 'registered C address' } ].
		  loadedLibraries do: [ :libPath |
			  rows add: { 'library'. libPath. 'dlopen (RTLD_LOCAL)' } ].
		  rows asArray ]
]

{ #category : 'external symbols' }
KaleidoscopeSession >> unregisterExternalSymbol: aSymbolNameString [

	^ self registerExternalSymbol: aSymbolNameString address: 0
]

{ #category : 'object compilation' }
KaleidoscopeSession >> compileSourceToObjectBytes: aSourceString target: aTargetSymbolOrTriple [

	^ (KaleidoscopeObjectCompiler new
		   session: self;
		   source: aSourceString;
		   target: aTargetSymbolOrTriple;
		   yourself) compileToObjectBytes
]

{ #category : 'object compilation' }
KaleidoscopeSession >> writeObjectFile: aPathOrFileReference forSource: aSourceString target: aTargetSymbolOrTriple [

	^ (KaleidoscopeObjectCompiler new
		   session: self;
		   source: aSourceString;
		   target: aTargetSymbolOrTriple;
		   yourself) writeObjectFile: aPathOrFileReference
]
