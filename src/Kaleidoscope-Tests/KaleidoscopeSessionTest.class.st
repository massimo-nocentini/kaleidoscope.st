Class {
	#name : 'KaleidoscopeSessionTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'helpers' }
KaleidoscopeSessionTest >> createEphemeralSessionWithHookAddress: hookAddrInteger intoWeak: aWeakArray [

	| ephemeral |
	ephemeral := KaleidoscopeSession new
		             backend: #orc;
		             yourself.
	ephemeral
		registerExternalSymbol: 'kal_ephemeral_gc_sym'
		address: hookAddrInteger.
	self assert:
		(ephemeral evaluate: 'extern kal_ephemeral_gc_sym(x); kal_ephemeral_gc_sym(10)') value >= 1.0.
	aWeakArray at: 1 put: ephemeral.
	ephemeral := nil
]

{ #category : 'helpers' }
KaleidoscopeSessionTest >> candidateTestSharedLibraryDirectories [

	| dirs envDir addDir |
	dirs := OrderedCollection new.
	addDir := [ :fileRef |
		          (fileRef notNil and: [ (dirs includes: fileRef) not ]) ifTrue: [
			          dirs add: fileRef ] ].
	envDir := [ OSEnvironment current at: 'KAL_TEST_LIB_DIR' ifAbsent: [ '' ] ]
		          on: Error
		          do: [ '' ].
	envDir isNotEmpty ifTrue: [ addDir value: envDir asFileReference ].
	[
		MCRepositoryGroup default repositories do: [ :repo |
			(repo respondsTo: #directory) ifTrue: [
				| repoDir |
				repoDir := [ repo directory ] on: Error do: [ nil ].
				(repoDir notNil and: [ repoDir exists ]) ifTrue: [
					addDir value: repoDir parent / 'build'.
					addDir value: repoDir / 'build' ] ] ] ]
		on: Error
		do: [ :ignore | ].
	(Smalltalk globals at: #IceRepository ifAbsent: [ nil ]) ifNotNil: [ :iceCls |
		[
			iceCls registry do: [ :iceRepo |
				iceRepo location ifNotNil: [ :loc |
					loc exists ifTrue: [ addDir value: loc / 'build' ] ] ] ]
			on: Error
			do: [ :ignore | ] ].
	#( 'build' '../build' '.' '..' ) do: [ :rel |
		addDir value: FileSystem workingDirectory / rel.
		addDir value: FileLocator imageDirectory asFileReference / rel ].
	^ dirs asArray
]

{ #category : 'helpers' }
KaleidoscopeSessionTest >> resolveTestSharedLibraryPathInDirectories: aDirectoryCollection [

	aDirectoryCollection do: [ :dir |
		#( 'libkal_test_ext.so' 'libkal_test_ext.dylib' ) do: [ :libName |
			| candidate |
			candidate := dir asFileReference / libName.
			candidate exists ifTrue: [ ^ candidate fullName ] ] ].
	self skip: 'Run scripts/build-test-fixtures.sh to build libkal_test_ext.so'
]

{ #category : 'helpers' }
KaleidoscopeSessionTest >> resolveTestSharedLibraryPathOrSkip [

	^ self resolveTestSharedLibraryPathInDirectories:
		  self candidateTestSharedLibraryDirectories
]

{ #category : 'helpers' }
KaleidoscopeSessionTest >> createOverwrittenSessionsForSymbol: symString addr1: addr1 addr2: addr2 firstWeak: aWeakArray [

	| s |
	s := KaleidoscopeSession new
		     backend: #orc;
		     yourself.
	s registerExternalSymbol: symString address: addr1.
	aWeakArray at: 1 put: s.
	s := KaleidoscopeSession new
		     backend: #orc;
		     yourself.
	s registerExternalSymbol: symString address: addr2.
	^ s
]

{ #category : 'helpers' }
KaleidoscopeSessionTest >> registerEphemeralOverridingSymbol: symString address: addrInt expectedAtZero: expectedFloat intoWeak: aWeakArray [

	| tempSession |
	tempSession := KaleidoscopeSession new
		               backend: #orc;
		               yourself.
	tempSession registerExternalSymbol: symString address: addrInt.
	self
		assert: (tempSession evaluate: 'extern ' , symString , '(x); ' , symString , '(0)') value
		equals: expectedFloat.
	aWeakArray at: 1 put: tempSession.
	tempSession := nil
]

{ #category : 'helpers' }
KaleidoscopeSessionTest >> assertDifferentialParityForScript: aScriptString expected: anExpectedFloat [

	| interpRes |
	interpRes := KaleidoscopeSession new
		             backend: #interpreter;
		             evaluate: aScriptString.
	self assert: interpRes value equals: anExpectedFloat.
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		0 to: 3 do: [ :opt |
			| orcRes |
			orcRes := KaleidoscopeSession new
				          backend: #orc;
				          optimizationLevel: opt;
				          evaluate: aScriptString.
			self assert: orcRes value equals: interpRes value.
			self assert: orcRes output equals: interpRes output ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testEvaluatesArithmeticAndFunctionsAcrossOrcAndInterpreterBackends [

	| engine unitsBefore autoSession interpSession autoDefRes autoEvalRes interpEvalRes orcSession orcRes |
	engine := LLVMOrcEngine default.
	unitsBefore := engine isAvailable
		               ifTrue: [ engine activeUnits size ]
		               ifFalse: [ 0 ].

	autoSession := KaleidoscopeSession new.
	self assert: autoSession effectiveBackend equals: (autoSession isOrcExecutionAvailable
			 ifTrue: [ #orc ]
			 ifFalse: [ #interpreter ]).
	autoDefRes := autoSession evaluate: 'def poly(x y) x * x + 2 * x * y + y * y'.
	self assert: autoDefRes value isNil.
	self assert: (autoDefRes irString includesSubstring: 'define double @kal.fn.poly(').
	autoEvalRes := autoSession evaluate: 'poly(3, 4)'.
	self assert: autoEvalRes value equals: 49.0.
	self assert: autoEvalRes backendUsed equals: autoSession effectiveBackend.

	interpSession := KaleidoscopeSession new
		                 backend: #interpreter;
		                 yourself.
	interpSession evaluate: 'def poly(x y) x * x + 2 * x * y + y * y'.
	interpEvalRes := interpSession evaluate: 'poly(3, 4)'.
	self assert: interpEvalRes value equals: 49.0.
	self assert: interpEvalRes backendUsed equals: #interpreter.

	autoSession isOrcExecutionAvailable ifTrue: [
		orcSession := KaleidoscopeSession new
			              backend: #orc;
			              optimizationLevel: 2;
			              yourself.
		orcRes := orcSession evaluate: 'def sq(z) z * z; sq(5) + sq(12)'.
		self assert: orcRes value equals: 169.0.
		self assert: orcRes backendUsed equals: #orc.
		"M1: one-shot evals retire their primitive unit in ensure:, leaving zero leaked units"
		self assert: engine activeUnits size equals: unitsBefore ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testUserDefinedExpAndMemsetNeverFoldAsCLibcallsAcrossO0ToO3 [

	| backends |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		0 to: 3 do: [ :opt |
			| session rExp rMem rSeq |
			session := KaleidoscopeSession new
				           backend: be;
				           optimizationLevel: opt;
				           yourself.
			"C1: TargetLibraryInfo must NEVER fold user @kal.fn.exp(0) to 1.0 or hijack @kal.fn.memset"
			rExp := session evaluate: 'def exp(x) x + 41; exp(0)'.
			self assert: rExp value equals: 41.0.

			rMem := session evaluate: 'def memset(a b c) a + b + c; memset(10, 20, 12)'.
			self assert: rMem value equals: 42.0.

			rSeq := session evaluate: 'def exp(x) x + 1; exp(5); def exp(x) x + 100; exp(5)'.
			self assert: rSeq allValues equals: #( 6.0 105.0 ).
			self assert: rSeq value equals: 105.0 ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testDifferentialParityForIfThenElseRecursionAndForLoopEndConditionOrder [

	| script |
	script :=
		'def fib(x) if x < 3 then 1 else fib(x - 1) + fib(x - 2);' , String lf
		, 'def count_iters(acc) (for i = 0, i < 3, 1 in acc = acc + 1) + acc;' , String lf
		, 'def sum_mut(acc) (for i = 1, i < 10, 1 in (acc = acc + i) + (i = i + 2)) + acc;' , String lf
		, 'fib(10) * 1000 + count_iters(0) * 100 + sum_mut(0)'.

	"fib(10)=55, count_iters(0)=4 (i=0,1,2,3 because endCond runs pre-increment!), sum_mut(0)=1+4+7+10=22 -> 55422.0"
	self assertDifferentialParityForScript: script expected: 55422.0
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testDifferentialParityForMutableParametersVarInSequentialAndDuplicateBindings [

	| script |
	script :=
		'def binary : 1 (x y) y;' , String lf
		, 'def fibi(x)' , String lf
		, '  if x < 3 then 1 else' , String lf
		, '  var a = 1, b = 1, c in' , String lf
		, '  (for i = 3, i < x in' , String lf
		, '     c = a + b :' , String lf
		, '     a = b :' , String lf
		, '     b = c) :' , String lf
		, '  b;' , String lf
		, 'def seq_and_dup(a)' , String lf
		, '  (var a = a + 1, b = a * 10 in b) + (var a = 100, a = a + 50 in a) + a;' , String lf
		, 'def mut_param(p) (p = p * 3) : (p + 2);' , String lf
		, 'fibi(10) * 1000 + seq_and_dup(4) + mut_param(5)'.

	"fibi(10)=55, seq_and_dup(4) = 50 + 150 + 4 = 204, mut_param(5) = 17 -> 55221.0"
	self assertDifferentialParityForScript: script expected: 55221.0
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testDifferentialParityForChapter6UserOperatorsAndUnaryMinusZero [

	| negZeroInterp negZeroOrc overrideScript |
	"H9: built-in unary - computes 0.0 - v so -0 yields +0.0 (high IEEE word sign bit = 0) on both backends"
	negZeroInterp := (KaleidoscopeSession new backend: #interpreter; evaluate: '-0') value.
	self assert: ((negZeroInterp at: 1) bitShift: -31) equals: 0.
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		negZeroOrc := (KaleidoscopeSession new backend: #orc; optimizationLevel: 3; evaluate: '-0') value.
		self assert: ((negZeroOrc at: 1) bitShift: -31) equals: 0 ].

	"Official Ch. 6 logical/comparison operators + L2 chained !! and - -"
	self
		assertDifferentialParityForScript:
			'def unary!(v) if v then 0 else 1;' , String lf
			, 'def binary> 10 (LHS RHS) RHS < LHS;' , String lf
			, 'def binary| 5 (LHS RHS) if LHS then 1 else if RHS then 1 else 0;' , String lf
			, 'def binary& 6 (LHS RHS) if !LHS then 0 else !!RHS;' , String lf
			, '(5 > 3 & 2 > 9 | !!7) * 100 + (- -6)'
		expected: 106.0.

	"H9: user-defined binary/ and unary- override built-in / and unary -, while built-in = < + - * are protected"
	overrideScript :=
		'def unary-(v) v + 100;' , String lf
		, 'def binary / 40 (a b) a * b + 1;' , String lf
		, '(-5) + (6 / 7)'.
	self assertDifferentialParityForScript: overrideScript expected: 148.0
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCapturesInterleavedPutchardAndPrintdWithSaturationAndTruncationCount [

	| ioScript backends |
	ioScript :=
		'extern putchard(x);' , String lf
		, 'extern printd(x);' , String lf
		, 'def binary : 1 (x y) y;' , String lf
		, 'putchard(65) : printd(42.5) : putchard(66) : putchard(10) : 7'.
	self assertDifferentialParityForScript: ioScript expected: 7.0.

	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| s1 r1 sSat rSat sTrunc rTrunc sUser rUser |
		s1 := KaleidoscopeSession new backend: be; yourself.
		r1 := s1 evaluate: ioScript.
		self assert: r1 output equals: 'A42.5' , String lf , 'B' , String lf.
		self assert: r1 truncatedOutputCount equals: 0.

		"M8: saturating putchard handles 1e24 (-> 255), -1e24 (-> 0), and 0.0/0.0 NaN (-> 0) without poison"
		sSat := KaleidoscopeSession new backend: be; yourself.
		rSat := sSat evaluate:
			'extern putchard(x); def binary : 1 (a b) b;' , String lf
			, 'var big = 1000000000000.0 * 1000000000000.0 in putchard(big) : putchard(0 - big) : putchard(0.0 / 0.0) : putchard(90)'.
		self
			assert: rSat output asByteArray
			equals: #[ 255 0 0 90 ].

		"M7: single-run output truncation reports exact truncatedOutputCount without re-running"
		sTrunc := KaleidoscopeSession new
			          backend: be;
			          maxOutputEvents: 5;
			          yourself.
		rTrunc := sTrunc evaluate:
			'extern putchard(x); for i = 0, i < 8, 1 in putchard(65 + i)'.
		"i = 0..8 -> 9 events total; first 5 ('ABCDE') stored, truncatedOutputCount = 4"
		self assert: rTrunc output equals: 'ABCDE'.
		self assert: rTrunc truncatedOutputCount equals: 4.

		"C1: user def putchard(x) overrides extern putchard(x) and emits @kal.fn.putchard"
		sUser := KaleidoscopeSession new backend: be; yourself.
		rUser := sUser evaluate: 'extern putchard(x); def putchard(x) x + 100; putchard(5)'.
		self assert: rUser value equals: 105.0.
		self assert: rUser output equals: '' ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCallsBuiltInCMathExternsAndHandlesIEEE754EdgeCasesWithoutExceptions [

	| mathScript interpMath orcMath backends |
	mathScript :=
		'extern sin(x); extern cos(x); extern atan2(y x); extern hypot(x y);' , String lf
		, 'extern pow(x y); extern sqrt(x); extern fabs(x); extern floor(x);' , String lf
		, 'extern ceil(x); extern round(x); extern fmin(x y); extern fmax(x y);' , String lf
		, 'extern copysign(x y);' , String lf
		, '(sin(0.7) * sin(0.7) + cos(0.7) * cos(0.7))' , String lf
		, '  + hypot(3, 4) + pow(2, 5) + sqrt(81) + fabs(-7.5)' , String lf
		, '  + floor(-2.3) + ceil(2.3) + round(-2.5) + fmin(4, 9) + fmax(4, 9)' , String lf
		, '  + copysign(5, -1) + atan2(0, -1)'.

	interpMath := (KaleidoscopeSession new backend: #interpreter; evaluate: mathScript) value.
	"1 + 5 + 32 + 9 + 7.5 + (-3) + 3 + (-3) + 4 + 9 + (-5) + pi = 59.5 + pi"
	self assert: (interpMath - (59.5 + Float pi)) abs < 1.0e-9.

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		orcMath := (KaleidoscopeSession new backend: #orc; optimizationLevel: 2; evaluate: mathScript) value.
		self assert: (orcMath - interpMath) abs < 1.0e-9.
		self
			assert: ((KaleidoscopeSession new backend: #orc; evaluate: 'extern j0(x); j0(0)') value - 1.0) abs
			< 1.0e-12 ].

	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| s posInf negInf nanDiv nanSqrt nanCmp ifNan |
		s := KaleidoscopeSession new backend: be; yourself.
		s evaluate: 'extern sqrt(x); extern log(x); extern fmin(a b); extern fmax(a b);'.
		posInf := (s evaluate: '1.0 / 0.0') value.
		self assert: (posInf isInfinite and: [ posInf > 0.0 ]).
		negInf := (s evaluate: '1.0 / ((0.0 - 1.0) * 0.0)') value.
		self assert: (negInf isInfinite and: [ negInf < 0.0 ]).
		nanDiv := (s evaluate: '0.0 / 0.0') value.
		self assert: nanDiv isNaN.
		nanSqrt := (s evaluate: 'sqrt(-1.0)') value.
		self assert: nanSqrt isNaN.
		self assert: (s evaluate: 'log(-1.0)') value isNaN.
		"H10: fcmp ult yields 1.0 when either operand is NaN; fcmp one 0.0 yields false on NaN; C fmin/fmax ignore single NaN"
		nanCmp := (s evaluate: '((0.0 / 0.0) < 1.0) + (1.0 < (0.0 / 0.0))') value.
		self assert: nanCmp equals: 2.0.
		ifNan := (s evaluate: '(if (0.0 / 0.0) then 10 else 20) + fmin(0.0 / 0.0, 7) + fmax(9, 0.0 / 0.0)') value.
		self assert: ifNan equals: 36.0 ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testLoadsExternalSharedLibraryAndCustomRegisteredSymbolsIncludingPutchardOverride [

	| session libPath grabUnit addrBuf hookAddr customRes restoredRes |
	session := KaleidoscopeSession new.
	LLVMOrcEngine isAvailable ifFalse: [
		self
			should: [ session loadLibrary: '/nonexistent/libkal.so' ]
			raise: KaleidoscopeCodegenError.
		^ self ].
	session isOrcExecutionAvailable ifFalse: [ ^ self skip ].

	libPath := self resolveTestSharedLibraryPathOrSkip.

	self should: [ session loadLibrary: '/nonexistent/does_not_exist_kal.so' ] raise: LLVMOrcError.

	session loadLibrary: libPath.
	self assert: (session loadedLibraries includes: libPath).
	self
		assert: (session evaluate:
				 'extern kal_c_triple_plus(x bias); extern kal_c_hypot3(a b c);' , String lf
				 , 'kal_c_triple_plus(10, 5) + kal_c_hypot3(3, 4, 12)') value
		equals: 48.0.

	"Grab function pointer of kal_custom_putchard_hook from loaded libkal_test_ext.so"
	addrBuf := ByteArray new: 8.
	grabUnit := LLVMOrcEngine default
		            compilePrimitiveIR: '
declare i64 @llvmir_prim_stack_value(i64)
declare ptr @llvmir_prim_bytes_data(i64, ptr)
declare i64 @llvmir_prim_true_obj()
declare void @llvmir_prim_pop_then_push(i64, i64)
declare double @kal_custom_putchard_hook(double)
declare void @kal_reset_hook_state()

define void @grab_hook() nounwind {
entry:
  call void @kal_reset_hook_state()
  %b = call i64 @llvmir_prim_stack_value(i64 0)
  %p = call ptr @llvmir_prim_bytes_data(i64 %b, ptr null)
  %a = ptrtoint ptr @kal_custom_putchard_hook to i64
  store i64 %a, ptr %p, align 8
  %t = call i64 @llvmir_prim_true_obj()
  call void @llvmir_prim_pop_then_push(i64 3, i64 %t)
  ret void
}
!llvmir.orc.extern_c = !{!0}
!0 = !{i32 1}
'
		            symbol: 'grab_hook'
		            name: 'kal_grab_hook'
		            optLevel: 0.
	[ LLVMOrcEngine default invokePrimitiveUnit: grabUnit with: addrBuf ]
		ensure: [ LLVMOrcEngine default retireCodeUnit: grabUnit ].
	hookAddr := addrBuf unsignedLongLongAt: 1.
	self assert: hookAddr > 0.

	[
		"C1 rule 2: custom registered putchard overrides @kal.rt.putchard capture"
		session registerExternalSymbol: 'putchard' address: hookAddr.
		customRes := session evaluate:
			'extern putchard(x); extern kal_get_hook_state(); putchard(65) + kal_get_hook_state()'.
		self assert: customRes value equals: 6502.0.
		self assert: customRes output equals: ''.

		"C1 rule 3: unregistering custom putchard restores @kal.rt.putchard session capture"
		session unregisterExternalSymbol: 'putchard'.
		restoredRes := session evaluate: 'putchard(90)'.
		self assert: restoredRes value equals: 0.0.
		self assert: restoredRes output equals: 'Z' ]
		ensure: [ [ session unregisterExternalSymbol: 'putchard' ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testEnforcesCallDepthAndLoopStepBudgetsAcrossOrcAndInterpreter [

	| backends |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| s tailErr boomErr loopErr okRes |
		s := KaleidoscopeSession new
			     backend: be;
			     optimizationLevel: 3;
			     maxCallDepth: 32;
			     maxLoopSteps: 250;
			     yourself.
		self assert: s maxCallDepth equals: 32.
		self assert: s maxLoopSteps equals: 250.

		tailErr := nil.
		[ s evaluate: 'def tail_inf(x) tail_inf(x + 1); tail_inf(0)' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | tailErr := ex ].
		self assert: tailErr notNil.
		self assert: tailErr limitKind equals: #callDepth.
		self assert: tailErr limit equals: 32.

		boomErr := nil.
		[ s evaluate: 'def boom(x) boom(x + 1) + boom(x + 2); boom(0)' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | boomErr := ex ].
		self assert: boomErr notNil.
		self assert: boomErr limitKind equals: #callDepth.

		loopErr := nil.
		[ s evaluate: 'var acc = 0 in (for i = 0, 1, 1 in acc = acc + 1) + acc' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | loopErr := ex ].
		self assert: loopErr notNil.
		self assert: loopErr limitKind equals: #loopBudget.
		self assert: loopErr limit equals: 250.

		"Bounded recursion and loops within budget still succeed cleanly after a trapped eval"
		okRes := s evaluate: 'var acc = 0 in (for i = 1, i < 10, 1 in acc = acc + i) + acc'.
		self assert: okRes value equals: 55.0 ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testSessionRedefinitionSameArityWinsAndArityChangeConflictRollsBackAtomically [

	| backends concSession sem results |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| s conflictErr |
		s := KaleidoscopeSession new
			     backend: be;
			     optimizationLevel: 3;
			     yourself.
		s evaluate: 'def foo(x) x + 1; def bar(x) foo(x) * 2'.
		self assert: (s evaluate: 'bar(5)') value equals: 12.0.

		"Same-arity redefinition updates existing callers even at -O3"
		s evaluate: 'def foo(x) x + 10'.
		self assert: (s evaluate: 'bar(5)') value equals: 30.0.

		"M9: arity-changing redefinition conflicting with existing caller bar raises KaleidoscopeCodegenError naming bar and rolls back atomically"
		conflictErr := nil.
		[ s evaluate: 'def binary $ 65 (a b) a + b; def foo(x y) x + y' ]
			on: KaleidoscopeCodegenError
			do: [ :ex | conflictErr := ex ].
		self assert: conflictErr notNil.
		self assert: (conflictErr messageText includesSubstring: 'bar').
		self deny: (s binaryPrecedence includesKey: '$').
		self assert: ((s definitions at: 'foo') prototype arity) equals: 1.
		self assert: (s evaluate: 'bar(5)') value equals: 30.0 ].

	"M10: concurrent evaluations on a shared KaleidoscopeSession serialize safely via Mutex"
	concSession := KaleidoscopeSession new.
	concSession evaluate: 'def sq(x) x * x'.
	sem := Semaphore new.
	results := Array new: 4.
	1 to: 4 do: [ :idx |
		[
			results at: idx put: (concSession evaluate: 'sq(' , idx asString , ')') value.
			sem signal ] fork ].
	4 timesRepeat: [ sem wait ].
	self assert: results equals: #( 1.0 4.0 9.0 16.0 )
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testHandles70KOutputOverflowPrintdSpecialFloatsAndRejectsWrongArityStandardIO [

	| backends expectedPrintd printdScript |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	expectedPrintd := String lf join: #( '-0.0' '-0.0' 'nan' 'inf' '-inf' '42.0' '3.25' '' ).
	printdScript :=
		'extern printd(x); extern copysign(a b); def binary : 1 (a b) b;' , String lf
		, 'printd(copysign(0.0, -1.0)) : printd((0.0 - 1.0) * 0.0) : printd(0.0 / 0.0)' , String lf
		, '  : printd(1.0 / 0.0) : printd(-1.0 / 0.0) : printd(42.0) : printd(3.25)'.

	self
		should: [ KaleidoscopeParser parseScript: 'extern putchard(a, b); putchard(1, 2);' ]
		raise: KaleidoscopeSyntaxError.
	self
		should: [ KaleidoscopeCodegen compileScriptToModule: 'extern putchard(a b); putchard(1, 2)' ]
		raise: KaleidoscopeCodegenError.
	self
		should: [ KaleidoscopeCodegen compileScriptToModule: 'extern printd(); printd()' ]
		raise: KaleidoscopeCodegenError.

	backends do: [ :be |
		| overflowRes printdRes wrongPutchardErr wrongPrintdErr mixedErr |
		overflowRes := (KaleidoscopeSession new
			                backend: be;
			                optimizationLevel: 2;
			                yourself)
			               evaluate: 'extern putchard(c); for i = 1, i < 70000, 1 in putchard(65)'.
		self assert: overflowRes output size equals: 65536.
		self assert: (overflowRes output allSatisfy: [ :ch | ch = $A ]).
		self assert: overflowRes truncatedOutputCount equals: 4464.

		printdRes := (KaleidoscopeSession new
			              backend: be;
			              optimizationLevel: 3;
			              yourself)
			             evaluate: printdScript.
		self assert: printdRes output equals: expectedPrintd.

		wrongPutchardErr := nil.
		[ (KaleidoscopeSession new backend: be; yourself)
			  evaluate: 'extern putchard(a b); putchard(1, 2);' ]
			on: KaleidoscopeCodegenError
			do: [ :ex | wrongPutchardErr := ex ].
		self assert: wrongPutchardErr notNil.
		self assert: (wrongPutchardErr messageText includesSubstring: 'putchard').
		self deny: (wrongPutchardErr messageText includesSubstring: 'requires ORC backend').

		wrongPrintdErr := nil.
		[ (KaleidoscopeSession new backend: be; yourself)
			  evaluate: 'extern printd(); printd();' ]
			on: KaleidoscopeCodegenError
			do: [ :ex | wrongPrintdErr := ex ].
		self assert: wrongPrintdErr notNil.
		self assert: (wrongPrintdErr messageText includesSubstring: 'printd').
		self deny: (wrongPrintdErr messageText includesSubstring: 'requires ORC backend').

		mixedErr := nil.
		[ (KaleidoscopeSession new backend: be; yourself)
			  evaluate: 'extern printd(x); extern putchard(a b); printd(1); putchard(1, 2)' ]
			on: KaleidoscopeCodegenError
			do: [ :ex | mixedErr := ex ].
		self assert: mixedErr notNil ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testForBodyMutationNestedIfForPhiAndProtectsBuiltInBinaryOperators [

	| mutScript nestedPhiScript interpMut interpPhi backends |
	mutScript :=
		'def binary : 1 (a b) b;' , String lf
		, 'var acc = 0 in (for i = 1, i < 10, 1 in (acc = acc + i : i = i + 3)) : acc'.
	interpMut := (KaleidoscopeSession new backend: #interpreter; evaluate: mutScript) value.
	self assert: interpMut equals: 15.0.

	nestedPhiScript :=
		'def binary : 1 (a b) b;' , String lf
		, 'def complex_cf(flag)' , String lf
		, '  var s = 0 in' , String lf
		, '  (if flag then' , String lf
		, '     ((for k = (if flag < 5 then 1 else 2), (if k < 4 then 1 else 0), (if flag then 1 else 2) in' , String lf
		, '        s = s + (if k < 3 then k * 10 else k * 100)) : s + 1)' , String lf
		, '   else' , String lf
		, '     ((for m = 1, m < 3, 1 in s = s + m) : s + 500));' , String lf
		, 'complex_cf(1) + complex_cf(0)'.
	interpPhi := (KaleidoscopeSession new backend: #interpreter; evaluate: nestedPhiScript) value.
	"complex_cf(1): k=1 (10, k<4 true -> k=2), k=2 (20, k<4 true -> k=3), k=3 (300, k<4 true -> k=4), k=4 (400, k<4 false -> exit) => s=730, +1 = 731; complex_cf(0): m=1,2,3 => s=6, +500 = 506; total = 1237.0"
	self assert: interpPhi equals: 1237.0.

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		#( 0 3 ) do: [ :opt |
			| orcMut orcPhi |
			orcMut := (KaleidoscopeSession new
				           backend: #orc;
				           optimizationLevel: opt;
				           evaluate: mutScript) value.
			self assert: (orcMut at: 1) equals: (interpMut at: 1).
			self assert: (orcMut at: 2) equals: (interpMut at: 2).

			orcPhi := (KaleidoscopeSession new
				           backend: #orc;
				           optimizationLevel: opt;
				           evaluate: nestedPhiScript) value.
			self assert: (orcPhi at: 1) equals: (interpPhi at: 1).
			self assert: (orcPhi at: 2) equals: (interpPhi at: 2) ] ].

	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| session |
		session := KaleidoscopeSession new backend: be; yourself.
		session evaluate: 'def binary : 1 (a b) b'.
		#( 'def binary = 50 (a b) a + b;'
		   'def binary + 5 (a b) a - b;'
		   'def binary - 5 (a b) a + b;'
		   'def binary * 5 (a b) a + b;'
		   'def binary < 90 (a b) a + b;'
		   'extern binary + (a b);' ) do: [ :badSrc |
			self
				should: [ session evaluate: badSrc ]
				raise: KaleidoscopeSyntaxError ].
		self assert: (session binaryPrecedence at: '=') equals: 2.
		self assert: (session binaryPrecedence at: '<') equals: 10.
		self assert: (session binaryPrecedence at: '+') equals: 20.
		self assert: (session binaryPrecedence at: '-') equals: 20.
		self assert: (session binaryPrecedence at: '*') equals: 40.
		self assert: (session evaluate: 'var x = 0 in (x = 1 + 2) : x') value equals: 3.0.
		self assert: (session evaluate: '1 + 2 < 10') value equals: 1.0.
		self assert: (session evaluate: '10 - 3 + 2') value equals: 9.0 ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testHyperbolicAndIEEE754MathExternParityAcrossOrcAndInterpreter [

	| backends hypScript interpHyp |
	hypScript :=
		'extern sinh(x); extern cosh(x); extern tanh(x); extern asinh(x); extern acosh(x); extern atanh(x);' , String lf
		, 'extern hypot(a b); extern pow(a b);' , String lf
		, '(cosh(1.25) * cosh(1.25) - sinh(1.25) * sinh(1.25))' , String lf
		, '  + tanh(1000.0) - tanh(-1000.0) + asinh(-2.0) + asinh(2.0)' , String lf
		, '  + acosh(2.0) + atanh(0.5) + pow(-2.0, 3.0) + pow(-2.0, -2.0)'.

	interpHyp := (KaleidoscopeSession new backend: #interpreter; evaluate: hypScript) value.
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		| orcHyp |
		orcHyp := (KaleidoscopeSession new backend: #orc; optimizationLevel: 2; evaluate: hypScript) value.
		self assert: (orcHyp - interpHyp) abs < 1.0e-9 ].

	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| s sinhNegZero asinhNegInf hypotNan hypotInfNan powNegOdd powZeroNeg powNegZeroNegOdd |
		s := KaleidoscopeSession new backend: be; yourself.
		s evaluate: 'extern sinh(x); extern cosh(x); extern tanh(x); extern asinh(x); extern hypot(a b); extern pow(a b);'.

		sinhNegZero := (s evaluate: 'sinh((0.0 - 1.0) * 0.0)') value.
		self assert: sinhNegZero equals: 0.0.
		self assert: ((sinhNegZero at: 1) bitShift: -31) equals: 1.
		self assert: (s evaluate: 'cosh(0.0)') value equals: 1.0.
		self assert: (s evaluate: 'tanh((1.0 / 0.0))') value equals: 1.0.
		self assert: (s evaluate: 'tanh((-1.0 / 0.0))') value equals: -1.0.

		asinhNegInf := (s evaluate: 'asinh(-1.0 / 0.0)') value.
		self assert: (asinhNegInf isInfinite and: [ asinhNegInf < 0.0 ]).

		hypotNan := (s evaluate: 'hypot(0.0 / 0.0, 5.0)') value.
		self assert: hypotNan isNaN.
		hypotInfNan := (s evaluate: 'hypot(1.0 / 0.0, 0.0 / 0.0)') value.
		self assert: (hypotInfNan isInfinite and: [ hypotInfNan > 0.0 ]).

		powNegOdd := (s evaluate: 'pow(-2.0, 3.0)') value.
		self assert: powNegOdd equals: -8.0.
		powZeroNeg := (s evaluate: 'pow(0.0, -3.0)') value.
		self assert: (powZeroNeg isInfinite and: [ powZeroNeg > 0.0 ]).
		powNegZeroNegOdd := (s evaluate: 'pow((0.0 - 1.0) * 0.0, -3.0)') value.
		self assert: (powNegZeroNegOdd isInfinite and: [ powNegZeroNegOdd < 0.0 ]) ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testTwentyEvaluationsMandelbrotRenderDisposeAndSelfFreeFinalizationRegistry [

	| engine unitsBefore session renderer form libPath addrBuf grabUnit hookAddr weak probeSession |
	engine := LLVMOrcEngine default.
	unitsBefore := engine isAvailable
		               ifTrue: [ engine activeUnits size ]
		               ifFalse: [ 0 ].

	session := KaleidoscopeSession new.
	session evaluate:
		'extern putchard(c);' , String lf
		, 'def binary> 10 (a b) b < a;' , String lf
		, 'def sq_escape(x y) if (x * x + y * y) > 4 then 1 else 20'.
	1 to: 20 do: [ :i |
		| res |
		session optimizationLevel: i \\ 4.
		res := session evaluate: 'putchard(65 + (' , (i \\ 26) asString , ')) + sq_escape(0.25 * ' , i asString , ', 0.5)'.
		self assert: res output size equals: 1 ].

	renderer := KaleidoscopeMandelbrotRenderer new
		            session: session;
		            kernelFunctionName: 'sq_escape';
		            width: 24;
		            height: 16;
		            rowsPerTile: 4;
		            yourself.
	form := renderer renderForm.
	self assert: form extent equals: 24 @ 16.

	renderer dispose.
	session dispose.
	self assert: session definitions isEmpty.
	self assert: session externals isEmpty.
	engine isAvailable ifTrue: [
		self assert: engine activeUnits size equals: unitsBefore ].

	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self ].

	"M10: FinalizationRegistry registration must NOT capture self, allowing GC + automatic symbol cleanup"
	libPath := self resolveTestSharedLibraryPathOrSkip.
	engine loadLibrary: libPath.
	addrBuf := ByteArray new: 8.
	grabUnit := engine
		            compilePrimitiveIR: '
declare i64 @llvmir_prim_stack_value(i64)
declare ptr @llvmir_prim_bytes_data(i64, ptr)
declare i64 @llvmir_prim_true_obj()
declare void @llvmir_prim_pop_then_push(i64, i64)
declare double @kal_custom_putchard_hook(double)

define void @grab_ephem_hook() nounwind {
entry:
  %b = call i64 @llvmir_prim_stack_value(i64 0)
  %p = call ptr @llvmir_prim_bytes_data(i64 %b, ptr null)
  %a = ptrtoint ptr @kal_custom_putchard_hook to i64
  store i64 %a, ptr %p, align 8
  %t = call i64 @llvmir_prim_true_obj()
  call void @llvmir_prim_pop_then_push(i64 3, i64 %t)
  ret void
}
!llvmir.orc.extern_c = !{!0}
!0 = !{i32 1}
'
		            symbol: 'grab_ephem_hook'
		            name: 'kal_grab_ephem_hook'
		            optLevel: 0.
	[ engine invokePrimitiveUnit: grabUnit with: addrBuf ]
		ensure: [ engine retireCodeUnit: grabUnit ].
	hookAddr := addrBuf unsignedLongLongAt: 1.
	self assert: hookAddr > 0.

	weak := WeakArray new: 1.
	self createEphemeralSessionWithHookAddress: hookAddr intoWeak: weak.
	5 timesRepeat: [
		Smalltalk garbageCollect.
		Processor yield ].
	self assert: (weak at: 1) isNil.

	probeSession := KaleidoscopeSession new backend: #orc; yourself.
	self
		should: [ probeSession evaluate: 'extern kal_ephemeral_gc_sym(x); kal_ephemeral_gc_sym(10)' ]
		raise: LLVMOrcError.
	probeSession dispose.
	self assert: engine activeUnits size equals: unitsBefore
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testAutoBackendFallsBackToInterpreterWhenOrcLacksInvokePrimitiveUnitAndExplicitOrcSignalsError [

	| legacyEngine autoSession res1 res2 orcSession renderer |
	legacyEngine := KaleidoscopeMockLegacyOrcEngine new
		                available: true;
		                invokeSupported: false;
		                yourself.

	autoSession := KaleidoscopeSession new.
	(autoSession instVarNamed: 'orcJIT') engine: legacyEngine.
	self assert: autoSession effectiveBackend equals: #interpreter.
	res1 := autoSession evaluate: '1 + 2'.
	self assert: res1 value equals: 3.0.
	self assert: res1 backendUsed equals: #interpreter.
	res2 := autoSession evaluate: 'extern sin(x); sin(0)'.
	self assert: res2 value equals: 0.0.
	self assert: res2 backendUsed equals: #interpreter.

	autoSession evaluate: 'def k2(x y) x + y'.
	renderer := KaleidoscopeMandelbrotRenderer new
		            session: autoSession;
		            kernelFunctionName: 'k2';
		            width: 4;
		            height: 3;
		            yourself.
	self assert: renderer renderFloatGrid size equals: 12.

	orcSession := KaleidoscopeSession new
		              backend: #orc;
		              yourself.
	(orcSession instVarNamed: 'orcJIT') engine: legacyEngine.
	self
		should: [ orcSession evaluate: '1 + 2' ]
		raise: KaleidoscopeCodegenError.
	self
		should: [ orcSession registerExternalSymbol: 'kal_dummy_sym' address: 12345 ]
		raise: KaleidoscopeCodegenError.

	autoSession backend: #orc.
	self
		should: [ renderer renderFloatGrid ]
		raise: KaleidoscopeCodegenError
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testNativeStackByteGuardAndClampedCallDepthPreventStackOverflowOnLargeVarFrames [

	| bindings bigDef big2Def clampInterp clampInterpErr |
	bindings := ', ' join: ((1 to: 600) collect: [ :i |
			             'v' , i asString , ' = ' , i asString ]).
	bigDef := 'def big(x) var ' , bindings , ' in big(x + 1) + v1 + v600'.
	big2Def := 'def big2(x y) var ' , bindings , ' in big2(x + 1, y) + v1 + v600'.

	clampInterp := KaleidoscopeSession new
		               backend: #interpreter;
		               maxCallDepth: 10000000;
		               maxStackBytes: 99999999;
		               yourself.
	self assert: clampInterp maxCallDepth equals: 8192.
	self assert: clampInterp maxStackBytes equals: 2097152.
	clampInterpErr := nil.
	[ clampInterp evaluate: 'def f(x) f(x + 1) * x; f(1)' ]
		on: KaleidoscopeExecutionLimitError
		do: [ :ex | clampInterpErr := ex ].
	self assert: clampInterpErr notNil.
	self assert: clampInterpErr limitKind equals: #callDepth.

	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self ].

	#( 0 2 ) do: [ :opt |
		| s bigErr clampSession clampErr |
		s := KaleidoscopeSession new
			     backend: #orc;
			     optimizationLevel: opt;
			     yourself.
		self assert: s maxCallDepth equals: 2048.
		bigErr := nil.
		[ s evaluate: bigDef , '; big(1)' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | bigErr := ex ].
		self assert: bigErr notNil.
		self assert: bigErr limitKind equals: #callDepth.

		clampSession := KaleidoscopeSession new
			                backend: #orc;
			                optimizationLevel: opt;
			                maxCallDepth: 10000000;
			                maxStackBytes: 99999999;
			                yourself.
		self assert: clampSession maxCallDepth equals: 8192.
		self assert: clampSession maxStackBytes equals: 2097152.
		clampErr := nil.
		[ clampSession evaluate: 'def f(x) f(x + 1) * x; f(1)' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | clampErr := ex ].
		self assert: clampErr notNil.
		self assert: clampErr limitKind equals: #callDepth ].

	[
		| tileSession renderer tileErr |
		tileSession := KaleidoscopeSession new
			               backend: #orc;
			               optimizationLevel: 0;
			               yourself.
		tileSession evaluate: big2Def.
		renderer := KaleidoscopeMandelbrotRenderer new
			            session: tileSession;
			            kernelFunctionName: 'big2';
			            width: 2;
			            height: 2;
			            rowsPerTile: 2;
			            yourself.
		tileErr := nil.
		[ renderer renderFloatGrid ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | tileErr := ex ].
		self assert: tileErr notNil.
		self assert: tileErr limitKind equals: #callDepth ] value
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCallStepBudgetAndRendererMaxTileStepsAbortExponentialCallAndSlowTileBombs [

	| backends |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #orc #interpreter )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		| s fibErr tileSession renderer tileErr |
		s := KaleidoscopeSession new
			     backend: be;
			     optimizationLevel: 2;
			     maxLoopSteps: 50000;
			     yourself.
		fibErr := nil.
		[ s evaluate: 'def fib(x) if x < 3 then 1 else fib(x - 1) + fib(x - 2); fib(35)' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | fibErr := ex ].
		self assert: fibErr notNil.
		self assert: fibErr limitKind equals: #loopBudget.
		self assert: fibErr limit equals: 50000.

		"Per-pixel cost (1000 steps) is well below maxLoopSteps (5000), while 64 pixels * 1000 = 64000 exceeds maxTileSteps (20000)"
		tileSession := KaleidoscopeSession new
			               backend: be;
			               optimizationLevel: 2;
			               maxLoopSteps: 5000;
			               yourself.
		tileSession evaluate: 'def slow_pix(x y) (for i = 1, i < 1000, 1 in 0) + x + y'.
		renderer := KaleidoscopeMandelbrotRenderer new
			            session: tileSession;
			            kernelFunctionName: 'slow_pix';
			            width: 16;
			            height: 4;
			            rowsPerTile: 4;
			            yourself.
		self assert: renderer maxTileSteps equals: 20000000.
		renderer maxTileSteps: 20000.
		self assert: renderer maxTileSteps equals: 20000.
		tileErr := nil.
		[ renderer renderFloatGrid ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | tileErr := ex ].
		self assert: tileErr notNil.
		self assert: tileErr limitKind equals: #loopBudget.
		self assert: tileErr limit equals: 20000 ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCustomExternalSymbolOwnershipAcrossMultipleSessionsDisposeAndGC [

	| engine addrBuf grabUnit floorAddr ceilAddr sessionA sessionB weak survivingSession probeSession |
	LLVMOrcEngine isAvailable ifFalse: [ ^ self ].
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self skip ].
	engine := LLVMOrcEngine default.

	addrBuf := ByteArray new: 16.
	grabUnit := engine
		            compilePrimitiveIR: '
declare double @floor(double)
declare double @ceil(double)
declare i64 @llvmir_prim_stack_value(i64)
declare ptr @llvmir_prim_writable_bytes_data(i64, ptr)
declare i64 @llvmir_prim_true_obj()
declare void @llvmir_prim_pop_then_push(i64, i64)

define void @grab_floor_ceil() nounwind {
entry:
  %b = call i64 @llvmir_prim_stack_value(i64 0)
  %p = call ptr @llvmir_prim_writable_bytes_data(i64 %b, ptr null)
  %a1 = ptrtoint ptr @floor to i64
  %a2 = ptrtoint ptr @ceil to i64
  store i64 %a1, ptr %p, align 8
  %p2 = getelementptr inbounds i64, ptr %p, i64 1
  store i64 %a2, ptr %p2, align 8
  %t = call i64 @llvmir_prim_true_obj()
  call void @llvmir_prim_pop_then_push(i64 3, i64 %t)
  ret void
}
'
		            symbol: 'grab_floor_ceil'
		            name: 'kal_grab_floor_ceil'
		            optLevel: 0.
	[ engine invokePrimitiveUnit: grabUnit with: addrBuf ]
		ensure: [ engine retireCodeUnit: grabUnit ].
	floorAddr := addrBuf unsignedLongLongAt: 1.
	ceilAddr := addrBuf unsignedLongLongAt: 9.
	self assert: floorAddr > 0.
	self assert: ceilAddr > 0.

	sessionA := KaleidoscopeSession new backend: #orc; yourself.
	sessionB := KaleidoscopeSession new backend: #orc; yourself.
	weak := WeakArray new: 1.
	survivingSession := nil.
	[
		"1. Session A registers kal_shared_sym -> floor; Session B overwrites kal_shared_sym -> ceil"
		sessionA registerExternalSymbol: 'kal_shared_sym' address: floorAddr.
		self
			assert: (sessionA evaluate: 'extern kal_shared_sym(x); kal_shared_sym(10.2)') value
			equals: 10.0.
		sessionB registerExternalSymbol: 'kal_shared_sym' address: ceilAddr.
		self
			assert: (sessionB evaluate: 'extern kal_shared_sym(x); kal_shared_sym(10.2)') value
			equals: 11.0.

		"Unregistering or disposing Session A must NOT tear down Session B's live registration!"
		sessionA unregisterExternalSymbol: 'kal_shared_sym'.
		sessionA dispose.
		self
			assert: (sessionB evaluate: 'kal_shared_sym(10.2)') value
			equals: 11.0.

		"2. Overwritten variable s := KaleidoscopeSession new twice + GC finalization must NOT tear down second session!"
		survivingSession := self
			                    createOverwrittenSessionsForSymbol: 'kal_gc_shared_sym'
			                    addr1: floorAddr
			                    addr2: ceilAddr
			                    firstWeak: weak.
		5 timesRepeat: [
			Smalltalk garbageCollect.
			Processor yield ].
		self assert: (weak at: 1) isNil.
		self
			assert: (survivingSession evaluate: 'extern kal_gc_shared_sym(x); kal_gc_shared_sym(10.2)') value
			equals: 11.0.

		"3. Disposing the current owners unregisters both symbols cleanly"
		sessionB dispose.
		survivingSession dispose.
		probeSession := KaleidoscopeSession new backend: #orc; yourself.
		[
			self
				should: [ probeSession evaluate: 'extern kal_shared_sym(x); kal_shared_sym(10.2)' ]
				raise: LLVMOrcError.
			self
				should: [ probeSession evaluate: 'extern kal_gc_shared_sym(x); kal_gc_shared_sym(10.2)' ]
				raise: LLVMOrcError ]
			ensure: [ probeSession dispose ] ]
		ensure: [
			[ sessionA dispose ] on: Error do: [ :ignore | ].
			[ sessionB dispose ] on: Error do: [ :ignore | ].
			survivingSession ifNotNil: [ [ survivingSession dispose ] on: Error do: [ :ignore | ] ].
			[ engine unregisterExternalSymbol: 'kal_shared_sym' ] on: Error do: [ :ignore | ].
			[ engine unregisterExternalSymbol: 'kal_gc_shared_sym' ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testEmitsOnlyReachableDefinitionsAndExternsAllowingPendingMutualRecursionAtO0 [

	| backends |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #orc #interpreter )
		            ifFalse: #( #interpreter ).
	backends do: [ :be |
		#( 0 2 ) do: [ :opt |
			| s r1 r2 renderer grid |
			s := KaleidoscopeSession new
				     backend: be;
				     optimizationLevel: opt;
				     yourself.
			r1 := s evaluate:
				      'extern odd_pending(n); def even_pending(n) if n then odd_pending(n - 1) else 1; 1 + 1;'.
			self assert: r1 value equals: 2.0.
			be == #orc ifTrue: [
				self deny: (r1 executionIRString includesSubstring: '@odd_pending').
				self deny: (r1 executionIRString includesSubstring: '@kal.fn.even_pending') ].

			"Unreferenced pending extern + helper must also not poison Mandelbrot tile compilation at -O0"
			s evaluate:
				'extern unlinked_future_ext(z); def unlinked_helper(z) unlinked_future_ext(z) * 2; def k2d(x y) x * 10 + y;'.
			renderer := KaleidoscopeMandelbrotRenderer new
				            session: s;
				            kernelFunctionName: 'k2d';
				            width: 3;
				            height: 2;
				            yourself.
			grid := renderer renderFloatGrid.
			self assert: grid size equals: 6.

			"Once odd_pending is defined, mutual recursion between even_pending and odd_pending executes cleanly at -O0"
			r2 := s evaluate:
				      'def odd_pending(n) if n then even_pending(n - 1) else 0; even_pending(4);'.
			self assert: r2 value equals: 1.0.
			self assert: (s evaluate: 'even_pending(5)') value equals: 0.0.

			"Newly defined function with arity mismatch against pending extern is still rejected immediately"
			self
				should: [ s evaluate: 'def bad_caller(z) unlinked_future_ext(z, 99); 1 + 1' ]
				raise: KaleidoscopeCodegenError ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testInterpreterCMathOneUlpAndSignedZeroParityWithOrcAndHonestSpecialFunctionErrors [

	| decls interp orc assertCloseAndSign |
	decls :=
		'extern fmod(x y); extern remainder(x y); extern round(x); extern floor(x); extern ceil(x);' , String lf
		, 'extern trunc(x); extern rint(x); extern nearbyint(x); extern fma(a b c);' , String lf
		, 'extern exp2(x); extern ldexp(x n); extern scalbn(x n); extern pow(x y);' , String lf
		, 'extern expm1(x); extern log1p(x); extern tanh(x); extern sinh(x); extern asinh(x); extern atanh(x);' , String lf
		, 'extern cbrt(x); extern nextafter(x y);'.

	interp := KaleidoscopeSession new backend: #interpreter; yourself.
	interp evaluate: decls.
	orc := KaleidoscopeSession isOrcExecutionAvailable
		       ifTrue: [
			       (KaleidoscopeSession new
				        backend: #orc;
				        optimizationLevel: 2;
				        yourself)
				       evaluate: decls;
				       yourself ]
		       ifFalse: [ nil ].

	assertCloseAndSign := [ :expr :expectedOrNil |
		                      | iv ov hiI loI hiO loO bitsI bitsO ulpDiff |
		                      iv := (interp evaluate: expr) value.
		                      expectedOrNil ifNotNil: [ :expVal |
			                      expVal = 0.0
				                      ifTrue: [
					                      self assert: iv equals: 0.0.
					                      self assert: (iv at: 1) equals: (expVal at: 1) ]
				                      ifFalse: [
					                      self
						                      assert: (iv - expVal) abs <= (expVal ulp max: Float fmin)
						                      description: expr , ' got ' , iv printString , ' expected ' , expVal printString ] ].
		                      orc ifNotNil: [
			                      ov := (orc evaluate: expr) value.
			                      ov = 0.0
				                      ifTrue: [
					                      self assert: iv equals: 0.0.
					                      self
						                      assert: (iv at: 1) = (ov at: 1)
						                      description: 'Signed zero mismatch on ' , expr ]
				                      ifFalse: [
					                      self
						                      assert: ((iv at: 1) bitShift: -31) = ((ov at: 1) bitShift: -31)
						                      description: 'Sign bit mismatch on ' , expr.
					                      hiI := iv at: 1.
					                      loI := iv at: 2.
					                      hiO := ov at: 1.
					                      loO := ov at: 2.
					                      bitsI := ((hiI bitAnd: 16r7FFFFFFF) bitShift: 32) + loI.
					                      bitsO := ((hiO bitAnd: 16r7FFFFFFF) bitShift: 32) + loO.
					                      ulpDiff := (bitsI - bitsO) abs.
					                      self
						                      assert: ulpDiff <= 1
						                      description: expr , ' differed by ' , ulpDiff asString
							                      , ' ulps (interp=' , iv printString , ', orc=' , ov printString , ')' ] ] ].

	"1. Exact fmod, remainder, and signed-zero preservation"
	assertCloseAndSign value: 'fmod(3.7, 0.1)' value: nil.
	assertCloseAndSign value: 'fmod((0.0 - 1.0) * 0.0, 2.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'remainder(3.7, 0.1)' value: nil.
	assertCloseAndSign value: 'remainder((0.0 - 1.0) * 0.0, 2.0)' value: -1.0 * 0.0.

	"2. Double-rounding-free round + signed-zero rounding functions"
	assertCloseAndSign value: 'round(0.49999999999999994)' value: 0.0.
	assertCloseAndSign value: 'round(-0.49999999999999994)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'round((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'floor((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'ceil((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'ceil(-0.7)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'trunc((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'trunc(-0.7)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'rint((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'rint(2.5)' value: 2.0.
	assertCloseAndSign value: 'rint(3.5)' value: 4.0.
	assertCloseAndSign value: 'rint(-0.5)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'nearbyint((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.

	"3. Single-rounding fma"
	assertCloseAndSign value: 'fma(0.1, 10.0, 0.0 - 1.0)' value: 5.551115123125783e-17.
	assertCloseAndSign value: 'fma((0.0 - 1.0) * 0.0, 1.0, (0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.

	"4. Exact exp2, ldexp, scalbn, nextafter, cbrt"
	assertCloseAndSign value: 'exp2(3.0)' value: 8.0.
	assertCloseAndSign value: 'exp2(3.5)' value: nil.
	assertCloseAndSign value: 'ldexp(1.5, 4)' value: 24.0.
	assertCloseAndSign value: 'scalbn(1.5, 4)' value: 24.0.
	assertCloseAndSign value: 'nextafter(0.0, -1.0)' value: nil.
	assertCloseAndSign value: 'cbrt(27.0)' value: 3.0.

	"5. Subnormal and high-precision pow"
	assertCloseAndSign value: 'pow(10.0, 0.0 - 320.0)' value: 1.0e-320.
	assertCloseAndSign value: 'pow(10.0, 0.0 - 320.5)' value: nil.

	"6. Small-argument < 1e-8 cancellation-free expm1, log1p, tanh, sinh, asinh, atanh"
	assertCloseAndSign value: 'expm1(0.00000000001)' value: nil.
	assertCloseAndSign value: 'expm1((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'log1p(0.00000000001)' value: nil.
	assertCloseAndSign value: 'log1p((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertCloseAndSign value: 'tanh(0.00000000001)' value: nil.
	assertCloseAndSign value: 'sinh(0.00000000001)' value: nil.
	assertCloseAndSign value: 'asinh(0.00000000001)' value: nil.
	assertCloseAndSign value: 'atanh(0.00000000001)' value: nil.

	"7. Non-elementary special functions signal clean 'requires ORC backend' on #interpreter while working on #orc"
	#( 'j0(1.0)' 'j1(1.0)' 'y0(1.0)' 'y1(1.0)' 'erf(0.5)' 'erfc(0.5)' 'tgamma(5.0)' 'lgamma(5.0)' )
		do: [ :callExpr |
			| fnName err |
			fnName := callExpr copyUpTo: $(.
			interp evaluate: 'extern ' , fnName , '(x);'.
			err := nil.
			[ interp evaluate: callExpr ]
				on: KaleidoscopeCodegenError
				do: [ :ex | err := ex ].
			self assert: err notNil.
			self assert: (err messageText includesSubstring: 'requires ORC backend').
			orc ifNotNil: [
				orc evaluate: 'extern ' , fnName , '(x);'.
				self assert: (orc evaluate: callExpr) value isFinite ] ].
	#( 'jn(2, 1.5)' 'yn(2, 1.5)' ) do: [ :callExpr |
		| fnName err |
		fnName := callExpr copyUpTo: $(.
		interp evaluate: 'extern ' , fnName , '(n x);'.
		err := nil.
		[ interp evaluate: callExpr ]
			on: KaleidoscopeCodegenError
			do: [ :ex | err := ex ].
		self assert: err notNil.
		self assert: (err messageText includesSubstring: 'requires ORC backend').
		orc ifNotNil: [
			orc evaluate: 'extern ' , fnName , '(n x);'.
			self assert: (orc evaluate: callExpr) value isFinite ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCallbackReEntrantEvaluationFailsFastWithoutDeadlockWhileAllowingSeparateSession [

	| tfCallbackCls runnerCls doubleTy sessionA sessionB cb reentrantErr resetErr otherSessionVal outerVal outerErr doneSem worker timedOut |
	LLVMOrcEngine isAvailable ifFalse: [ ^ self ].
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self skip ].
	tfCallbackCls := Smalltalk globals at: #TFCallback ifAbsent: [ ^ self skip ].
	runnerCls := Smalltalk globals at: #TFSameThreadRunner ifAbsent: [ ^ self skip ].
	doubleTy := (Smalltalk globals at: #TFBasicType ifAbsent: [ ^ self skip ]) double.

	sessionA := KaleidoscopeSession new backend: #orc; yourself.
	sessionB := KaleidoscopeSession new backend: #orc; yourself.
	reentrantErr := nil.
	resetErr := nil.
	otherSessionVal := nil.
	outerVal := nil.
	outerErr := nil.

	cb := tfCallbackCls
		      forCallback: [ :argVal |
			      [ sessionA evaluate: '1 + 1' ]
				      on: KaleidoscopeCodegenError
				      do: [ :ex | reentrantErr := ex ].
			      [ sessionA reset ]
				      on: KaleidoscopeCodegenError
				      do: [ :ex | resetErr := ex ].
			      otherSessionVal := (sessionB evaluate: '40 + 2') value.
			      argVal + (otherSessionVal ifNil: [ 0.0 ]) ]
		      parameters: { doubleTy }
		      returnType: doubleTy
		      runner: runnerCls uniqueInstance.

	doneSem := Semaphore new.
	worker := nil.
	[
		sessionA
			registerExternalSymbol: 'kal_m6_reentrant_cb'
			address: cb tfPointerAddress.
		worker := [
			          [
				          outerVal := (sessionA evaluate:
						                       'extern kal_m6_reentrant_cb(x); kal_m6_reentrant_cb(5)') value ]
				          on: Error
				          do: [ :ex | outerErr := ex ].
			          doneSem signal ] fork.
		timedOut := doneSem waitTimeoutMilliseconds: 1500.
		self deny: timedOut description: 'Callback re-entrancy deadlocked on KaleidoscopeSession mutex!'.
		self assert: outerErr isNil.
		self assert: reentrantErr notNil.
		self assert: (reentrantErr messageText asLowercase includesSubstring: 're-entrant').
		self assert: resetErr notNil.
		self assert: otherSessionVal equals: 42.0.
		self assert: outerVal equals: 47.0.
		self assert: (sessionA evaluate: '10 + 5') value equals: 15.0 ]
		ensure: [
			cb yourself.
			(worker notNil and: [ worker isTerminated not ]) ifTrue: [
				[ worker terminate ] on: Error do: [ :ignore | ] ].
			[ sessionA dispose ] on: Error do: [ :ignore | ].
			[ sessionB dispose ] on: Error do: [ :ignore | ].
			[ LLVMOrcEngine default unregisterExternalSymbol: 'kal_m6_reentrant_cb' ]
				on: Error
				do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCurtailmentMidEvaluationRollsBackDefinitionsExternalsAndOperatorPrecedenceAtomically [

	| session startedSem worker |
	session := KaleidoscopeSession new
		           backend: #interpreter;
		           maxLoopSteps: 1000000000;
		           yourself.
	session evaluate: 'def existing_fn(x) x * 3'.

	startedSem := Semaphore new.
	worker := [
		          startedSem signal.
		          session evaluate:
			          'extern ghost_ext(z); def keep_away(x) x + 1; def binary $ 55 (a b) a + b; for i = 1, 1, 1 in 0' ]
		          forkAt: Processor activePriority - 1.
	startedSem wait.
	(Delay forMilliseconds: 40) wait.
	worker terminate.
	Processor yield.

	self deny: (session definitions includesKey: 'keep_away').
	self deny: (session externals includesKey: 'ghost_ext').
	self deny: (session binaryPrecedence includesKey: '$').
	self assert: (session definitions includesKey: 'existing_fn').
	self assert: (session evaluate: 'existing_fn(7)') value equals: 21.0
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testExternalLibraryFixtureDiscoveryWithUnsetEnvVarAndGracefulSkipWhenAbsent [

	| emptyDir skippedMsg resolvedPath s |
	emptyDir := FileLocator temp / ('kal_m7_empty_' , Time microsecondClockValue asString).
	emptyDir ensureCreateDirectory.
	[
		skippedMsg := nil.
		[ self resolveTestSharedLibraryPathInDirectories: { emptyDir } ]
			on: TestSkipped
			do: [ :ex | skippedMsg := ex messageText ].
		self assert: skippedMsg notNil.
		self assert: (skippedMsg includesSubstring: 'scripts/build-test-fixtures.sh') ]
		ensure: [ [ emptyDir ensureDeleteAll ] on: Error do: [ :ignore | ] ].

	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self ].
	resolvedPath := self resolveTestSharedLibraryPathOrSkip.
	self assert: resolvedPath asFileReference exists.
	s := KaleidoscopeSession new backend: #orc; yourself.
	[
		s loadLibrary: resolvedPath.
		self
			assert: (s evaluate: 'extern kal_c_triple_plus(x b); kal_c_triple_plus(7, 4)') value
			equals: 25.0 ]
		ensure: [ s dispose ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testConcurrentPreemptingEvaluationsAndYieldingCallbackWithConcurrentRendererNeverLatchSession [

	| sharedSession doneSem resLock successes errors tfCallbackCls runnerCls doubleTy yieldSession cb renderDone evalDone cbEntered renderer renderProc evalProc postEvalRes |
	"Part (a): 2 Smalltalk processes each running 60 evaluations on the SAME KaleidoscopeSession (backend: #auto) with multi-function scripts and Processor yield must achieve 120/120 successes and 0 false re-entrancy rejections"
	sharedSession := KaleidoscopeSession new
		                 backend: #auto;
		                 optimizationLevel: 1;
		                 yourself.
	sharedSession evaluate: 'def base_fn(x) x * 2 + 1'.
	doneSem := Semaphore new.
	resLock := Mutex new.
	successes := OrderedCollection new.
	errors := OrderedCollection new.
	[
		1 to: 2 do: [ :workerId |
			[
				1 to: 60 do: [ :iter |
					| script expected |
					script := 'def h1_a(z) base_fn(z) + 3; def h1_b(z) h1_a(z) * 2; def h1_c(z) h1_b(z) - z; h1_c('
						          , iter asString , ')'.
					expected := (((iter * 2 + 1 + 3) * 2) - iter) asFloat.
					[
						| res |
						iter even ifTrue: [ Processor yield ].
						res := sharedSession evaluate: script.
						resLock critical: [
							res value = expected
								ifTrue: [ successes add: res value ]
								ifFalse: [ errors add: 'Mismatch: ' , res value printString ] ] ]
						on: Error
						do: [ :ex |
							resLock critical: [
								errors add: ex class name , ': ' , (ex messageText ifNil: [ '' ]) ] ].
					Processor yield ].
				doneSem signal ] fork ].
		2 timesRepeat: [
			self
				deny: (doneSem waitTimeoutMilliseconds: 30000)
				description: 'Concurrent 2x60 evaluations timed out' ].
		self
			assert: errors isEmpty
			description: 'Expected 0 concurrent errors, got ' , errors size asString , ': '
				, (errors first: (errors size min: 3)) printString.
		self assert: successes size equals: 120 ]
		ensure: [ [ sharedSession dispose ] on: Error do: [ :ignore | ] ].

	"Part (b): Evaluation whose C callback yields while a concurrent process renders tiles on the same session must NEVER latch native execution state"
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self ].
	tfCallbackCls := Smalltalk globals at: #TFCallback ifAbsent: [ ^ self ].
	runnerCls := Smalltalk globals at: #TFSameThreadRunner ifAbsent: [ ^ self ].
	doubleTy := (Smalltalk globals at: #TFBasicType ifAbsent: [ ^ self ]) double.

	yieldSession := KaleidoscopeSession new
		                backend: #orc;
		                optimizationLevel: 1;
		                yourself.
	cbEntered := false.
	cb := tfCallbackCls
		      forCallback: [ :x |
			      cbEntered := true.
			      3 timesRepeat: [ Processor yield ].
			      x + 10.0 ]
		      parameters: { doubleTy }
		      returnType: doubleTy
		      runner: runnerCls uniqueInstance.
	renderDone := Semaphore new.
	evalDone := Semaphore new.
	renderProc := nil.
	evalProc := nil.
	[
		yieldSession
			registerExternalSymbol: 'kal_h1_yield_cb'
			address: cb tfPointerAddress.
		yieldSession evaluate:
			'extern kal_h1_yield_cb(x); def h1_tile_k(x y) kal_h1_yield_cb(x) + y'.
		renderer := KaleidoscopeMandelbrotRenderer new
			            session: yieldSession;
			            kernelFunctionName: 'h1_tile_k';
			            width: 4;
			            height: 6;
			            rowsPerTile: 1;
			            yourself.
		renderProc := [
			              [ renderer renderFloatGrid ]
				              on: KaleidoscopeCodegenError
				              do: [ :ignore | ].
			              renderDone signal ]
			              forkAt: Processor highIOPriority - 1.
		evalProc := [
			            [ yieldSession evaluate: 'kal_h1_yield_cb(5.0)' ]
				            on: KaleidoscopeCodegenError
				            do: [ :ignore | ].
			            evalDone signal ]
			            forkAt: Processor highIOPriority - 1.
		self
			deny: (renderDone waitTimeoutMilliseconds: 5000)
			description: 'Concurrent renderer timed out during yielding callback'.
		self
			deny: (evalDone waitTimeoutMilliseconds: 5000)
			description: 'Yielding callback evaluation timed out'.
		self assert: cbEntered.

		"Session MUST remain completely unlatched and usable for subsequent evaluate:, renderFloatGrid, and dispose"
		postEvalRes := yieldSession evaluate: 'kal_h1_yield_cb(32.0)'.
		self assert: postEvalRes value equals: 42.0.
		self assert: renderer renderFloatGrid size equals: 24.
		yieldSession dispose.
		self assert: yieldSession definitions isEmpty ]
		ensure: [
			cb yourself.
			(renderProc notNil and: [ renderProc isTerminated not ]) ifTrue: [
				[ renderProc terminate ] on: Error do: [ :ignore | ] ].
			(evalProc notNil and: [ evalProc isTerminated not ]) ifTrue: [
				[ evalProc terminate ] on: Error do: [ :ignore | ] ].
			[ yieldSession dispose ] on: Error do: [ :ignore | ].
			[ LLVMOrcEngine default unregisterExternalSymbol: 'kal_h1_yield_cb' ]
				on: Error
				do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testCallbackCallingSessionAccessorsAndMutatorsFailsFastWithoutDeadlock [

	| tfCallbackCls runnerCls doubleTy session caught outerVal outerErr doneSem worker cb timedOut |
	LLVMOrcEngine isAvailable ifFalse: [ ^ self ].
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self skip ].
	tfCallbackCls := Smalltalk globals at: #TFCallback ifAbsent: [ ^ self ].
	runnerCls := Smalltalk globals at: #TFSameThreadRunner ifAbsent: [ ^ self ].
	doubleTy := (Smalltalk globals at: #TFBasicType ifAbsent: [ ^ self ]) double.

	session := KaleidoscopeSession new
		           backend: #orc;
		           optimizationLevel: 1;
		           yourself.
	session evaluate: 'def m1_helper(z) z + 1'.
	caught := OrderedCollection new.
	outerVal := nil.
	outerErr := nil.
	doneSem := Semaphore new.
	worker := nil.
	cb := nil.
	[
		cb := tfCallbackCls
			      forCallback: [ :argVal |
				      {
					      ('symbolSummaryRows' -> [ session symbolSummaryRows ]).
					      ('customExternalSymbols' -> [ session customExternalSymbols ]).
					      ('loadedLibraries' -> [ session loadedLibraries ]).
					      ('hasCustomExternalSymbol:' -> [ session hasCustomExternalSymbol: 'foo' ]).
					      ('definitions' -> [ session definitions ]).
					      ('externals' -> [ session externals ]).
					      ('binaryPrecedence' -> [ session binaryPrecedence ]).
					      ('reset' -> [ session reset ]).
					      ('loadLibrary:' -> [ session loadLibrary: '' ]).
					      ('registerExternalSymbol:address:' -> [ session registerExternalSymbol: 'bar' address: 1 ]).
					      ('unregisterExternalSymbol:' -> [ session unregisterExternalSymbol: 'foo' ]).
					      ('dispose' -> [ session dispose ]) } do: [ :assoc |
					      [ assoc value value ]
						      on: KaleidoscopeCodegenError
						      do: [ :ex | caught add: assoc key -> ex messageText ] ].
				      argVal + caught size asFloat ]
			      parameters: { doubleTy }
			      returnType: doubleTy
			      runner: runnerCls uniqueInstance.
		session
			registerExternalSymbol: 'kal_m1_accessors_cb'
			address: cb tfPointerAddress.
		worker := [
			          [
				          outerVal := (session evaluate:
						                       'extern kal_m1_accessors_cb(x); kal_m1_accessors_cb(30.0)') value ]
				          on: Error
				          do: [ :ex | outerErr := ex ].
			          doneSem signal ] fork.
		timedOut := doneSem waitTimeoutMilliseconds: 2000.
		self
			deny: timedOut
			description: 'Session accessor/mutator inside C callback deadlocked on mutex!'.
		self assert: outerErr isNil.
		self assert: caught size equals: 12.
		self assert: (caught allSatisfy: [ :assoc |
				 assoc value asLowercase includesSubstring: 're-entrant' ]).
		self assert: outerVal equals: 42.0.
		self assert: (session evaluate: 'm1_helper(41.0)') value equals: 42.0 ]
		ensure: [
			cb yourself.
			(worker notNil and: [ worker isTerminated not ]) ifTrue: [
				[ worker terminate ] on: Error do: [ :ignore | ] ].
			[ session dispose ] on: Error do: [ :ignore | ].
			[ LLVMOrcEngine default unregisterExternalSymbol: 'kal_m1_accessors_cb' ]
				on: Error
				do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testDisposingOrGarbageCollectingNewerSessionRestoresPriorSessionCustomExternalSymbolAddress [

	| engine addrBuf helperUnit addrA addrB sessionA sessionB weakB probeSession |
	LLVMOrcEngine isAvailable ifFalse: [ ^ self ].
	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [ ^ self skip ].
	engine := LLVMOrcEngine default.

	addrBuf := ByteArray new: 16.
	helperUnit := engine
		              compilePrimitiveIR: '
declare i64 @llvmir_prim_stack_value(i64)
declare ptr @llvmir_prim_writable_bytes_data(i64, ptr)
declare i64 @llvmir_prim_true_obj()
declare void @llvmir_prim_pop_then_push(i64, i64)

define internal double @m2_c_fn_a(double %x) nounwind {
entry:
  %r = fadd double %x, 101.0
  ret double %r
}

define internal double @m2_c_fn_b(double %x) nounwind {
entry:
  %r = fadd double %x, 202.0
  ret double %r
}

define void @grab_m2_fns() nounwind {
entry:
  %b = call i64 @llvmir_prim_stack_value(i64 0)
  %p = call ptr @llvmir_prim_writable_bytes_data(i64 %b, ptr null)
  %a1 = ptrtoint ptr @m2_c_fn_a to i64
  %a2 = ptrtoint ptr @m2_c_fn_b to i64
  store i64 %a1, ptr %p, align 8
  %p2 = getelementptr inbounds i64, ptr %p, i64 1
  store i64 %a2, ptr %p2, align 8
  %t = call i64 @llvmir_prim_true_obj()
  call void @llvmir_prim_pop_then_push(i64 3, i64 %t)
  ret void
}
'
		              symbol: 'grab_m2_fns'
		              name: 'kal_m2_fn_stubs'
		              optLevel: 0.
	engine invokePrimitiveUnit: helperUnit with: addrBuf.
	addrA := addrBuf unsignedLongLongAt: 1.
	addrB := addrBuf unsignedLongLongAt: 9.
	self assert: addrA > 0.
	self assert: addrB > 0.

	sessionA := KaleidoscopeSession new backend: #orc; yourself.
	sessionB := KaleidoscopeSession new backend: #orc; yourself.
	weakB := WeakArray new: 1.
	[
		"1. Explicit dispose of newer Session B must restore Session A's addrA (101.0)"
		sessionA registerExternalSymbol: 'kal_sym_m2' address: addrA.
		self
			assert: (sessionA evaluate: 'extern kal_sym_m2(x); kal_sym_m2(0);') value
			equals: 101.0.
		sessionB registerExternalSymbol: 'kal_sym_m2' address: addrB.
		self
			assert: (sessionB evaluate: 'extern kal_sym_m2(x); kal_sym_m2(0);') value
			equals: 202.0.

		sessionB dispose.
		self assert: (sessionA hasCustomExternalSymbol: 'kal_sym_m2').
		self
			assert: (sessionA evaluate: 'extern kal_sym_m2(x); kal_sym_m2(0);') value
			equals: 101.0.

		"2. Garbage collection of newer ephemeral Session B without explicit dispose must ALSO restore Session A's addrA (101.0)"
		sessionA registerExternalSymbol: 'kal_sym_m2_gc' address: addrA.
		self
			assert: (sessionA evaluate: 'extern kal_sym_m2_gc(x); kal_sym_m2_gc(0);') value
			equals: 101.0.
		self
			registerEphemeralOverridingSymbol: 'kal_sym_m2_gc'
			address: addrB
			expectedAtZero: 202.0
			intoWeak: weakB.
		5 timesRepeat: [
			Smalltalk garbageCollect.
			Processor yield ].
		self assert: (weakB at: 1) isNil.
		self assert: (sessionA hasCustomExternalSymbol: 'kal_sym_m2_gc').
		self
			assert: (sessionA evaluate: 'extern kal_sym_m2_gc(x); kal_sym_m2_gc(0);') value
			equals: 101.0.

		"3. Disposing Session A unregisters both symbols cleanly from LLVMOrcEngine"
		sessionA dispose.
		probeSession := KaleidoscopeSession new backend: #orc; yourself.
		[
			self
				should: [ probeSession evaluate: 'extern kal_sym_m2(x); kal_sym_m2(0);' ]
				raise: LLVMOrcError.
			self
				should: [ probeSession evaluate: 'extern kal_sym_m2_gc(x); kal_sym_m2_gc(0);' ]
				raise: LLVMOrcError ]
			ensure: [ probeSession dispose ] ]
		ensure: [
			[ sessionA dispose ] on: Error do: [ :ignore | ].
			[ sessionB dispose ] on: Error do: [ :ignore | ].
			[ engine unregisterExternalSymbol: 'kal_sym_m2' ] on: Error do: [ :ignore | ].
			[ engine unregisterExternalSymbol: 'kal_sym_m2_gc' ] on: Error do: [ :ignore | ].
			[ engine retireCodeUnit: helperUnit ] on: Error do: [ :ignore | ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testLogNaNPayneHanekTrigLargeArgumentsCbrtAndLdexpScalbnNaNExponentParity [

	| decls interp orc floatFromBits64 assertUlpAtMostOne |
	decls :=
		'extern log(x); extern log10(x); extern log2(x);' , String lf
		, 'extern sin(x); extern cos(x); extern tan(x);' , String lf
		, 'extern cbrt(x); extern ldexp(x n); extern scalbn(x n);'.
	interp := KaleidoscopeSession new backend: #interpreter; yourself.
	interp evaluate: decls.
	orc := KaleidoscopeSession isOrcExecutionAvailable
		       ifTrue: [
			       (KaleidoscopeSession new
				        backend: #orc;
				        optimizationLevel: 2;
				        yourself)
				       evaluate: decls;
				       yourself ]
		       ifFalse: [ nil ].
	floatFromBits64 := [ :u64 |
		                   | f |
		                   f := Float basicNew: 2.
		                   f
			                   at: 1 put: ((u64 bitShift: -32) bitAnd: 16rFFFFFFFF);
			                   at: 2 put: (u64 bitAnd: 16rFFFFFFFF).
		                   f ].

	assertUlpAtMostOne := [ :expr :refFloatOrNil |
		                      | iv target bitsI bitsT ulpDiff |
		                      iv := (interp evaluate: expr) value.
		                      target := orc
			                                ifNotNil: [ (orc evaluate: expr) value ]
			                                ifNil: [ refFloatOrNil ].
		                      target ifNotNil: [
			                      target = 0.0
				                      ifTrue: [
					                      self assert: iv equals: 0.0.
					                      self
						                      assert: (iv at: 1) = (target at: 1)
						                      description: 'Signed zero mismatch on ' , expr ]
				                      ifFalse: [
					                      self
						                      assert: ((iv at: 1) bitShift: -31) = ((target at: 1) bitShift: -31)
						                      description: 'Sign mismatch on ' , expr.
					                      bitsI := (((iv at: 1) bitAnd: 16r7FFFFFFF) bitShift: 32) + (iv at: 2).
					                      bitsT := (((target at: 1) bitAnd: 16r7FFFFFFF) bitShift: 32) + (target at: 2).
					                      ulpDiff := (bitsI - bitsT) abs.
					                      self
						                      assert: ulpDiff <= 1
						                      description: expr , ' differed by ' , ulpDiff asString
							                      , ' ulps (interp=' , iv hex , ', target=' , target hex , ')' ] ] ].

	"1. log / log10 / log2 on NaN, -0.0, +0.0, +Inf, and negative arguments"
	#( 'log(0.0 / 0.0)' 'log10(0.0 / 0.0)' 'log2(0.0 / 0.0)'
	   'sin(1.0 / 0.0)' 'cos(-1.0 / 0.0)' 'tan(0.0 / 0.0)' ) do: [ :nanExpr |
		self assert: (interp evaluate: nanExpr) value isNaN.
		orc ifNotNil: [ self assert: (orc evaluate: nanExpr) value isNaN ] ].
	#( 'log(0.0)' 'log10(0.0)' 'log2(0.0)' ) do: [ :negInfExpr |
		| iv |
		iv := (interp evaluate: negInfExpr) value.
		self assert: (iv isInfinite and: [ iv < 0.0 ]).
		orc ifNotNil: [
			| ov |
			ov := (orc evaluate: negInfExpr) value.
			self assert: (ov isInfinite and: [ ov < 0.0 ]) ] ].
	#( 'log(1.0 / 0.0)' 'log10(1.0 / 0.0)' 'log2(1.0 / 0.0)' ) do: [ :posInfExpr |
		| iv |
		iv := (interp evaluate: posInfExpr) value.
		self assert: (iv isInfinite and: [ iv > 0.0 ]).
		orc ifNotNil: [
			| ov |
			ov := (orc evaluate: posInfExpr) value.
			self assert: (ov isInfinite and: [ ov > 0.0 ]) ] ].

	"2. Payne-Hanek range reduction for sin / cos / tan across small, negative-zero, and large magnitudes"
	assertUlpAtMostOne value: 'sin((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertUlpAtMostOne value: 'tan((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.
	assertUlpAtMostOne value: 'cos((0.0 - 1.0) * 0.0)' value: 1.0.
	assertUlpAtMostOne value: 'cos(1000.0)' value: (floatFromBits64 value: 16r3FE1FF026793F1BB).
	assertUlpAtMostOne value: 'cos(100000.0)' value: (floatFromBits64 value: 16rBFEFFAC3841B3DA7).
	assertUlpAtMostOne value: 'cos(1000000000000000.0)' value: (floatFromBits64 value: 16rBFE06C154609D33F).
	assertUlpAtMostOne value: 'cos(1000000000000000000000000.0)' value: (floatFromBits64 value: 16r3FEA8A40B338F7F7).
	assertUlpAtMostOne value: 'cos(-1000000000000000000000000.0)' value: (floatFromBits64 value: 16r3FEA8A40B338F7F7).
	assertUlpAtMostOne value: 'sin(100000.0)' value: (floatFromBits64 value: 16r3FA24DAA9C527E96).
	assertUlpAtMostOne value: 'sin(1000000000000000000000000.0)' value: (floatFromBits64 value: 16rBFE1E0C9E0E2A9B5).
	assertUlpAtMostOne value: 'sin(-1000000000000000000000000.0)' value: (floatFromBits64 value: 16r3FE1E0C9E0E2A9B5).
	assertUlpAtMostOne value: 'tan(1000.0)' value: (floatFromBits64 value: 16r3FF786729F34311A).
	assertUlpAtMostOne value: 'tan(100000.0)' value: (floatFromBits64 value: 16rBFA250A9D503313D).
	assertUlpAtMostOne value: 'tan(1000000000000000000000000.0)' value: (floatFromBits64 value: 16rBFE58E5921562853).

	"3. 1-ULP cbrt across small, negative, and exact cube values"
	assertUlpAtMostOne value: 'cbrt(0.0000000001)' value: (floatFromBits64 value: 16r3F3E6B4B396428E8).
	assertUlpAtMostOne value: 'cbrt(-0.0000000001)' value: (floatFromBits64 value: 16rBF3E6B4B396428E8).
	assertUlpAtMostOne value: 'cbrt(27.0)' value: 3.0.
	assertUlpAtMostOne value: 'cbrt((0.0 - 1.0) * 0.0)' value: -1.0 * 0.0.

	"4. ldexp / scalbn with NaN exponent match @llvm.fptosi.sat.i32.f64(NaN) == 0"
	assertUlpAtMostOne value: 'ldexp(3.5, 0.0 / 0.0)' value: 3.5.
	assertUlpAtMostOne value: 'scalbn(3.5, 0.0 / 0.0)' value: 3.5.
	assertUlpAtMostOne value: 'ldexp((0.0 - 1.0) * 0.0, 0.0 / 0.0)' value: -1.0 * 0.0.
	self assert: (interp evaluate: 'ldexp(0.0 / 0.0, 0.0 / 0.0)') value isNaN.
	orc ifNotNil: [
		self assert: (orc evaluate: 'ldexp(0.0 / 0.0, 0.0 / 0.0)') value isNaN ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testDistinctStackByteVsDepthMessagesUnifiedStepMessageAndConstantIfDeadBranchAtO0 [

	| backends bindings120 def120 |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).

	"1. L-2: Execution step budget message explicitly mentions both calls and loop iterations"
	backends do: [ :be |
		| s stepErr depthErr |
		s := KaleidoscopeSession new
			     backend: be;
			     optimizationLevel: 2;
			     maxCallDepth: 24;
			     maxLoopSteps: 120;
			     yourself.
		stepErr := nil.
		[ s evaluate: 'for i = 0, 1, 1 in 0' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | stepErr := ex ].
		self assert: stepErr notNil.
		self assert: stepErr limitKind equals: #loopBudget.
		self
			assert: stepErr messageText
			equals: 'Maximum execution step budget exceeded (calls and loop iterations: 120)'.

		depthErr := nil.
		[ s evaluate: 'def d_rec(x) d_rec(x + 1) + 1; d_rec(0)' ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | depthErr := ex ].
		self assert: depthErr notNil.
		self assert: depthErr limitKind equals: #callDepth.
		self
			assert: depthErr messageText
			equals: 'Maximum call recursion depth exceeded (24)' ].

	"2. L-1: Recursive function with 120 vars at maxCallDepth: 2048 on -O0 traps via stack-byte budget (trap code 4) with distinct stack frame byte message"
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		| sO0 stackErr |
		bindings120 := ', ' join: ((1 to: 120) collect: [ :i |
				               'v' , i asString , ' = ' , i asString ]).
		def120 := 'def rec120(x) var ' , bindings120 , ' in rec120(x + 1) + v1 + v120; rec120(1)'.
		sO0 := KaleidoscopeSession new
			       backend: #orc;
			       optimizationLevel: 0;
			       maxCallDepth: 2048;
			       yourself.
		stackErr := nil.
		[ sO0 evaluate: def120 ]
			on: KaleidoscopeExecutionLimitError
			do: [ :ex | stackErr := ex ].
		self assert: stackErr notNil.
		self assert: stackErr limitKind equals: #callDepth.
		self assert: stackErr limit equals: sO0 maxStackBytes.
		self
			assert: stackErr messageText
			equals: 'Maximum native call stack frame budget exceeded (' , sO0 maxStackBytes asString , ' bytes)' ].

	"3. L-3: Constant-condition dead if-branches with unlinked externs succeed at -O0..-O3 while still validating arity and undeclared symbols"
	backends do: [ :be |
		0 to: 3 do: [ :opt |
			| s resFalse resTrue renderer grid |
			s := KaleidoscopeSession new
				     backend: be;
				     optimizationLevel: opt;
				     yourself.
			resFalse := s evaluate: 'extern nosuchfn_l3(n); if 0 then nosuchfn_l3(1) else 5;'.
			self assert: resFalse value equals: 5.0.
			resTrue := s evaluate: 'if 1 then 7 else nosuchfn_l3(2);'.
			self assert: resTrue value equals: 7.0.

			s evaluate: 'def k_l3(x y) if 0 then nosuchfn_l3(x) else x + y;'.
			renderer := KaleidoscopeMandelbrotRenderer new
				            session: s;
				            kernelFunctionName: 'k_l3';
				            optimizationLevel: opt;
				            width: 3;
				            height: 2;
				            yourself.
			grid := renderer renderFloatGrid.
			self assert: grid size equals: 6.

			"Dead branches MUST still be AST/codegen validated for undeclared symbols, wrong arity, and unknown variables"
			self
				should: [ s evaluate: 'if 0 then completely_undeclared_l3(1) else 5;' ]
				raise: KaleidoscopeCodegenError.
			self
				should: [ s evaluate: 'if 0 then nosuchfn_l3(1, 2) else 5;' ]
				raise: KaleidoscopeCodegenError.
			self
				should: [ s evaluate: 'if 0 then unknown_var_l3 + 1 else 5;' ]
				raise: KaleidoscopeCodegenError ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testFailedEvaluationUnlocksSessionAndCompletesRollbackBeforeErrorHandlersRun [

	| backends assertUnlockedDuringHandler |
	backends := KaleidoscopeSession isOrcExecutionAvailable
		            ifTrue: #( #interpreter #orc )
		            ifFalse: #( #interpreter ).

	assertUnlockedDuringHandler := [ :session :failingBlock :expectedErrorClass :extraCheckBlock |
		                               | unitsBefore readySem resumeSem p1Done p2Done capturedEx proc1 proc2 readyTimedOut p2Defs p2Exts p2Prec p2Rows p2EvalVal p2Err p2TimedOut |
		                               unitsBefore := LLVMOrcEngine isAvailable
			                                              ifTrue: [ LLVMOrcEngine default activeUnits size ]
			                                              ifFalse: [ 0 ].
		                               readySem := Semaphore new.
		                               resumeSem := Semaphore new.
		                               p1Done := Semaphore new.
		                               p2Done := Semaphore new.
		                               capturedEx := nil.
		                               proc1 := nil.
		                               proc2 := nil.
		                               p2Defs := nil.
		                               p2Exts := nil.
		                               p2Prec := nil.
		                               p2Rows := nil.
		                               p2EvalVal := nil.
		                               p2Err := nil.
		                               [
			                               proc1 := [
				                                        [ failingBlock value ]
					                                        on: Error
					                                        do: [ :ex |
						                                        capturedEx := ex.
						                                        readySem signal.
						                                        resumeSem wait ].
				                                        p1Done signal ] fork.
			                               readyTimedOut := readySem waitTimeoutMilliseconds: 2000.
			                               self
				                               deny: readyTimedOut
				                               description: 'Failing action did not reach outer on: Error do: handler'.
			                               self assert: (capturedEx isKindOf: expectedErrorClass).
			                               LLVMOrcEngine isAvailable ifTrue: [
				                               self assert: LLVMOrcEngine default activeUnits size equals: unitsBefore ].

			                               proc2 := [
				                                        [
					                                        p2Defs := session definitions.
					                                        p2Exts := session externals.
					                                        p2Prec := session binaryPrecedence.
					                                        p2Rows := session symbolSummaryRows.
					                                        p2EvalVal := (session evaluate: 'baseline_fn(2)') value ]
					                                        on: Error
					                                        do: [ :ex | p2Err := ex ].
				                                        p2Done signal ] fork.
			                               p2TimedOut := p2Done waitTimeoutMilliseconds: 1500.
			                               self
				                               deny: p2TimedOut
				                               description: 'Session mutex remained locked while caller suspended in on: Error do: ('
					                               , expectedErrorClass name , ')'.
			                               self assert: p2Err isNil.
			                               self assert: p2EvalVal equals: 42.0.
			                               self deny: (p2Defs includesKey: 'should_rollback').
			                               self deny: (p2Exts includesKey: 'ghost_m1').
			                               self deny: (p2Prec includesKey: '$').
			                               self deny: (p2Rows anySatisfy: [ :row |
					                                row second = 'should_rollback' or: [ row second = 'ghost_m1' ] ]).
			                               extraCheckBlock value: capturedEx ]
			                               ensure: [
				                               resumeSem signal.
				                               (proc2 notNil and: [ proc2 isTerminated not ]) ifTrue: [
					                               [ proc2 terminate ] on: Error do: [ :ignore | ] ].
				                               (proc1 notNil and: [ p1Done waitTimeoutMilliseconds: 500 ]) ifTrue: [
					                               proc1 isTerminated ifFalse: [
						                               [ proc1 terminate ] on: Error do: [ :ignore | ] ] ] ] ].

	backends do: [ :be |
		| s renderer passedEx |
		s := KaleidoscopeSession new
			     backend: be;
			     optimizationLevel: 2;
			     maxLoopSteps: 50;
			     yourself.
		[
			s evaluate: 'def baseline_fn(x) x + 40; def bomb_tile(x y) (for i = 1, 1, 1 in 0) + x + y'.

			"1. Syntax error unlocks mutex before on: Error do: runs and preserves source location"
			assertUnlockedDuringHandler
				value: s
				value: [ s evaluate: 'def g(x' ]
				value: KaleidoscopeSyntaxError
				value: [ :ex | self assert: ex location notNil ].

			"2. Multi-statement codegen error rolls back def, extern, and binary precedence AND unlocks before on: Error do:"
			assertUnlockedDuringHandler
				value: s
				value: [
					s evaluate:
						'extern ghost_m1(z); def binary $ 65 (a b) a + b; def should_rollback(x) x + 1; no_such_var + 1' ]
				value: KaleidoscopeCodegenError
				value: [ :ex |
					self assert: ex location notNil.
					self assert: (ex messageText includesSubstring: 'no_such_var') ].

			"3. Execution limit error unlocks mutex before on: Error do: and preserves limitKind and limit"
			assertUnlockedDuringHandler
				value: s
				value: [ s evaluate: 'for i = 1, 1, 1 in 0' ]
				value: KaleidoscopeExecutionLimitError
				value: [ :ex |
					self assert: ex limitKind equals: #loopBudget.
					self assert: ex limit equals: 50 ].

			"4. KaleidoscopeMandelbrotRenderer tile trap unlocks session mutex before on: Error do:"
			renderer := KaleidoscopeMandelbrotRenderer new
				            session: s;
				            kernelFunctionName: 'bomb_tile';
				            width: 4;
				            height: 4;
				            rowsPerTile: 2;
				            yourself.
			assertUnlockedDuringHandler
				value: s
				value: [ renderer renderFloatGrid ]
				value: KaleidoscopeExecutionLimitError
				value: [ :ex | self assert: ex limitKind equals: #loopBudget ].

			"5. On #orc, LLVMOrcError during evaluate:, loadLibrary:, and renderer tile compilation also unlocks and rolls back"
			be == #orc ifTrue: [
				assertUnlockedDuringHandler
					value: s
					value: [ s evaluate: 'extern ghost_m1(z); def should_rollback(x) x + 1; ghost_m1(1.0)' ]
					value: LLVMOrcError
					value: [ :ex | self assert: ex messageText isNotEmpty ].
				assertUnlockedDuringHandler
					value: s
					value: [ s loadLibrary: '/nonexistent/kal_m1_missing_shared_lib.so' ]
					value: LLVMOrcError
					value: [ :ex | self assert: ex messageText isNotEmpty ].
				s evaluate: 'extern kal_m1_unlinked_tile_ext(z); def bad_orc_tile(x y) kal_m1_unlinked_tile_ext(x) + y'.
				renderer kernelFunctionName: 'bad_orc_tile'.
				assertUnlockedDuringHandler
					value: s
					value: [ renderer renderFloatGrid ]
					value: LLVMOrcError
					value: [ :ex | self assert: ex messageText isNotEmpty ] ].

			"6. Same-process recovery inside on: Error do: sees rollback immediately, preserves newly defined functions, and supports ex pass"
			passedEx := nil.
			[
				[
					s evaluate:
						'extern doomed_ext(z); def binary $ 65 (a b) a + b; def doomed(x) x + 1; bad_var + 1' ]
					on: KaleidoscopeCodegenError
					do: [ :ex |
						self deny: (s definitions includesKey: 'doomed').
						self deny: (s externals includesKey: 'doomed_ext').
						self deny: (s binaryPrecedence includesKey: '$').
						s evaluate: 'def keeper(x) x + 7;'.
						ex pass ] ]
				on: KaleidoscopeError
				do: [ :outerEx | passedEx := outerEx ].
			self assert: (passedEx isKindOf: KaleidoscopeCodegenError).
			self deny: (s definitions includesKey: 'doomed').
			self deny: (s externals includesKey: 'doomed_ext').
			self deny: (s binaryPrecedence includesKey: '$').
			self assert: (s definitions includesKey: 'keeper').
			self assert: (s evaluate: 'keeper(3)') value equals: 10.0 ]
			ensure: [ [ s dispose ] on: Error do: [ :ignore | ] ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testAcosAndAsinNearUnityMatchOrcWithinOneUlp [

	| decls interp orc floatFromBits64 assertUlpAtMostOne cases |
	decls := 'extern acos(x); extern asin(x); extern atan(x); extern atan2(y x); extern ldexp(x n);'.
	interp := KaleidoscopeSession new backend: #interpreter; yourself.
	interp evaluate: decls.
	orc := KaleidoscopeSession isOrcExecutionAvailable
		       ifTrue: [
			       (KaleidoscopeSession new
				        backend: #orc;
				        optimizationLevel: 2;
				        yourself)
				       evaluate: decls;
				       yourself ]
		       ifFalse: [ nil ].

	floatFromBits64 := [ :u64 |
		                   | f |
		                   f := Float basicNew: 2.
		                   f
			                   at: 1 put: ((u64 bitShift: -32) bitAnd: 16rFFFFFFFF);
			                   at: 2 put: (u64 bitAnd: 16rFFFFFFFF).
		                   f ].

	assertUlpAtMostOne := [ :expr :refBits64 |
		                      | iv target bitsI bitsT ulpDiff |
		                      iv := (interp evaluate: expr) value.
		                      target := orc
			                                ifNotNil: [ (orc evaluate: expr) value ]
			                                ifNil: [ floatFromBits64 value: refBits64 ].
		                      target = 0.0
			                      ifTrue: [
				                      self assert: iv equals: 0.0.
				                      self
					                      assert: (iv at: 1) = (target at: 1)
					                      description: 'Signed zero mismatch on ' , expr ]
			                      ifFalse: [
				                      self
					                      assert: ((iv at: 1) bitShift: -31) = ((target at: 1) bitShift: -31)
					                      description: 'Sign mismatch on ' , expr.
				                      bitsI := (((iv at: 1) bitAnd: 16r7FFFFFFF) bitShift: 32) + (iv at: 2).
				                      bitsT := (((target at: 1) bitAnd: 16r7FFFFFFF) bitShift: 32) + (target at: 2).
				                      ulpDiff := (bitsI - bitsT) abs.
				                      self
					                      assert: ulpDiff <= 1
					                      description: expr , ' differed by ' , ulpDiff asString
						                      , ' ulps (interp=' , iv hex , ', target=' , target hex , ')' ] ].

	cases := {
		         { 'acos(1.0 - ldexp(1.0, -20))'. 16r3F56A09E84AABA17 }.
		         { 'acos(1.0 - ldexp(1.0, -40))'. 16r3EB6A09E667F3DAF }.
		         { 'acos(1.0 - ldexp(1.0, -50))'. 16r3E66A09E667F3BCD }.
		         { 'acos(1.0 - ldexp(1.0, -52))'. 16r3E56A09E667F3BCD }.
		         { 'acos(1.0 - ldexp(1.0, -53))'. 16r3E50000000000000 }.
		         { 'acos(-1.0 + ldexp(1.0, -20))'. 16r40091F27407397C1 }.
		         { 'acos(-1.0 + ldexp(1.0, -40))'. 16r400921FA9F3F39E4 }.
		         { 'acos(-1.0 + ldexp(1.0, -50))'. 16r400921FB4E9C057F }.
		         { 'acos(0.999999)'. 16r3F572BA46065AF16 }.
		         { 'acos(-0.999999)'. 16r40091F15DFB82062 }.
		         { 'acos(0.7071067811865476)'. 16r3FE921FB54442D18 }.
		         { 'acos(-0.7071067811865476)'. 16r4002D97C7F3321D2 }.
		         { 'acos(0.5)'. 16r3FF0C152382D7366 }.
		         { 'acos(-0.5)'. 16r4000C152382D7366 }.
		         { 'acos(0.000000000001)'. 16r3FF921FB54441B81 }.
		         { 'acos(-0.000000000001)'. 16r3FF921FB54443EB0 }.
		         { 'acos(0.0)'. 16r3FF921FB54442D18 }.
		         { 'acos((0.0 - 1.0) * 0.0)'. 16r3FF921FB54442D18 }.
		         { 'acos(1.0)'. 16r0000000000000000 }.
		         { 'acos(-1.0)'. 16r400921FB54442D18 }.
		         { 'asin(1.0 - ldexp(1.0, -20))'. 16r3FF91C532CA3026A }.
		         { 'asin(1.0 - ldexp(1.0, -40))'. 16r3FF921F9EA3A46B0 }.
		         { 'asin(1.0 - ldexp(1.0, -50))'. 16r3FF921FB48F3DDE5 }.
		         { 'asin(1.0 - ldexp(1.0, -52))'. 16r3FF921FB4E9C057F }.
		         { 'asin(1.0 - ldexp(1.0, -53))'. 16r3FF921FB50442D18 }.
		         { 'asin(-1.0 + ldexp(1.0, -20))'. 16rBFF91C532CA3026A }.
		         { 'asin(-1.0 + ldexp(1.0, -40))'. 16rBFF921F9EA3A46B0 }.
		         { 'asin(-1.0 + ldexp(1.0, -50))'. 16rBFF921FB48F3DDE5 }.
		         { 'asin(0.999999)'. 16r3FF91C306B2C13AD }.
		         { 'asin(-0.999999)'. 16rBFF91C306B2C13AD }.
		         { 'asin(0.7071067811865476)'. 16r3FE921FB54442D19 }.
		         { 'asin(-0.7071067811865476)'. 16rBFE921FB54442D19 }.
		         { 'asin(0.5)'. 16r3FE0C152382D7366 }.
		         { 'asin(-0.5)'. 16rBFE0C152382D7366 }.
		         { 'asin(0.000000000001)'. 16r3D719799812DEA11 }.
		         { 'asin(-0.000000000001)'. 16rBD719799812DEA11 }.
		         { 'asin(0.0)'. 16r0000000000000000 }.
		         { 'asin((0.0 - 1.0) * 0.0)'. 16r8000000000000000 }.
		         { 'asin(1.0)'. 16r3FF921FB54442D18 }.
		         { 'asin(-1.0)'. 16rBFF921FB54442D18 }.
		         { 'atan(1.0 / 0.0)'. 16r3FF921FB54442D18 }.
		         { 'atan(-1.0 / 0.0)'. 16rBFF921FB54442D18 }.
		         { 'atan((0.0 - 1.0) * 0.0)'. 16r8000000000000000 }.
		         { 'atan2(1.0 / 0.0, 1.0 / 0.0)'. 16r3FE921FB54442D18 }.
		         { 'atan2(-1.0 / 0.0, -1.0 / 0.0)'. 16rC002D97C7F3321D2 }.
		         { 'atan2((0.0 - 1.0) * 0.0, 0.0)'. 16r8000000000000000 }.
		         { 'atan2((0.0 - 1.0) * 0.0, (0.0 - 1.0) * 0.0)'. 16rC00921FB54442D18 } }.
	cases do: [ :pair | assertUlpAtMostOne value: pair first value: pair second ].

	#( 'acos(1.5)' 'acos(-1.5)' 'acos(1.0 / 0.0)' 'acos(-1.0 / 0.0)' 'acos(0.0 / 0.0)'
	   'asin(1.5)' 'asin(-1.5)' 'asin(1.0 / 0.0)' 'asin(-1.0 / 0.0)' 'asin(0.0 / 0.0)' )
		do: [ :nanExpr |
			self assert: (interp evaluate: nanExpr) value isNaN.
			orc ifNotNil: [ self assert: (orc evaluate: nanExpr) value isNaN ] ]
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testSmallRatioAtan2AndExactSingleRoundedHypotMatchOrcWithinOneUlp [

	| decls interp probe orc kalFloatExpr assertUlpAtMostOne tinyNeg tinyPos |
	decls := 'extern atan2(y x); extern hypot(x y); extern ldexp(x n);'.
	interp := KaleidoscopeSession new backend: #interpreter; yourself.
	interp evaluate: decls.
	probe := KaleidoscopeSession new.
	orc := probe effectiveBackend == #orc
		       ifTrue: [
			       (KaleidoscopeSession new
				        backend: #orc;
				        optimizationLevel: 2;
				        yourself)
				       evaluate: decls;
				       yourself ]
		       ifFalse: [ nil ].

	kalFloatExpr := [ :aFloat |
		                | frac magExpr |
		                frac := aFloat abs asTrueFraction.
		                magExpr := frac isInteger
			                           ifTrue: [
				                           | tz |
				                           tz := frac lowBit - 1.
				                           'ldexp(' , (frac bitShift: tz negated) asString , '.0, '
				                           , tz asString , '.0)' ]
			                           ifFalse: [
				                           'ldexp(' , frac numerator asString , '.0, 0.0 - '
				                           , (frac denominator highBit - 1) asString , '.0)' ].
		                aFloat < 0.0
			                ifTrue: [ '(0.0 - ' , magExpr , ')' ]
			                ifFalse: [ magExpr ] ].

	assertUlpAtMostOne := [ :expr :refFloat |
		                      | iv target bitsI bitsT ulpDiff |
		                      iv := (interp evaluate: expr) value.
		                      target := orc
			                                ifNotNil: [ (orc evaluate: expr) value ]
			                                ifNil: [ refFloat ].
		                      target isInfinite
			                      ifTrue: [
				                      self assert: iv isInfinite.
				                      self assert: (iv > 0.0) equals: (target > 0.0) ]
			                      ifFalse: [
				                      target = 0.0
					                      ifTrue: [
						                      self assert: iv equals: 0.0.
						                      self
							                      assert: (iv at: 1) = (target at: 1)
							                      description: 'Signed zero mismatch on ' , expr ]
					                      ifFalse: [
						                      self deny: iv = 0.0 description: expr , ' unexpectedly collapsed to 0.0'.
						                      self
							                      assert: ((iv at: 1) bitShift: -31) = ((target at: 1) bitShift: -31)
							                      description: 'Sign mismatch on ' , expr.
						                      bitsI := (((iv at: 1) bitAnd: 16r7FFFFFFF) bitShift: 32) + (iv at: 2).
						                      bitsT := (((target at: 1) bitAnd: 16r7FFFFFFF) bitShift: 32) + (target at: 2).
						                      ulpDiff := (bitsI - bitsT) abs.
						                      self
							                      assert: ulpDiff <= 1
							                      description: expr , ' differed by ' , ulpDiff asString
								                      , ' ulps (interp=' , iv hex , ', target=' , target hex , ')' ] ] ].

	"L-1: Small-ratio atan2 below 2^-200 (~6e-61) and across x > 0 / x < 0 must never collapse to 0.0"
	tinyNeg := (interp evaluate: 'atan2(0.0 - ldexp(1.0, 0.0 - 201.0), 1.0)') value.
	self deny: tinyNeg = 0.0.
	assertUlpAtMostOne
		value: 'atan2(0.0 - ldexp(1.0, 0.0 - 201.0), 1.0)'
		value: (-1.0 timesTwoPower: -201).
	tinyPos := (interp evaluate: 'atan2(ldexp(1.0, 0.0 - 300.0), 1.0)') value.
	self deny: tinyPos = 0.0.
	assertUlpAtMostOne
		value: 'atan2(ldexp(1.0, 0.0 - 300.0), 1.0)'
		value: (1.0 timesTwoPower: -300).
	assertUlpAtMostOne
		value: 'atan2(ldexp(1.0, 0.0 - 1074.0), 1.0)'
		value: (1.0 timesTwoPower: -1074).
	assertUlpAtMostOne
		value: 'atan2(0.0 - ldexp(1.0, 0.0 - 1074.0), 2.0)'
		value: -1.0 * 0.0.
	assertUlpAtMostOne
		value: 'atan2(' , (kalFloatExpr value: 1.0e-50) , ', 0.0 - 1.0)'
		value: Float pi.
	assertUlpAtMostOne
		value: 'atan2(' , (kalFloatExpr value: -1.0e-50) , ', 0.0 - 1.0)'
		value: 0.0 - Float pi.
	assertUlpAtMostOne
		value: 'atan2(ldexp(1.0, 0.0 - 40.0), 0.0 - 1.0)'
		value: Float pi - (1.0 timesTwoPower: -40).

	"L-2: Single-rounded hypot across extreme subnormal/underflow/overflow/tricky ratios within <= 1 ULP"
	assertUlpAtMostOne
		value: 'hypot(' , (kalFloatExpr value: 3.0e-150) , ', ' , (kalFloatExpr value: 4.0e-150) , ')'
		value: 5.0e-150.
	assertUlpAtMostOne
		value: 'hypot(' , (kalFloatExpr value: 3.0e-200) , ', ' , (kalFloatExpr value: 4.0e-200) , ')'
		value: 5.0e-200.
	assertUlpAtMostOne
		value: 'hypot(' , (kalFloatExpr value: 3.0e-310) , ', ' , (kalFloatExpr value: 4.0e-310) , ')'
		value: 5.0e-310.
	assertUlpAtMostOne
		value: 'hypot(ldexp(3.0, 0.0 - 1070.0), ldexp(4.0, 0.0 - 1070.0))'
		value: (5.0 timesTwoPower: -1070).
	assertUlpAtMostOne
		value: 'hypot(1.2345678901234567, 0.9876543210987654)'
		value: ((Float basicNew: 2)
				 at: 1 put: 16r3FF94BD9;
				 at: 2 put: 16rDE1BFD99;
				 yourself).
	assertUlpAtMostOne
		value: 'hypot(' , (kalFloatExpr value: 1.0e150) , ', ' , (kalFloatExpr value: 1.0e-150) , ')'
		value: 1.0e150.
	assertUlpAtMostOne
		value: 'hypot(0.9999999999999999, 1.0000000000000002)'
		value: 1.4142135623730951.
	assertUlpAtMostOne
		value: 'hypot(' , (kalFloatExpr value: Float fmax) , ', ' , (kalFloatExpr value: Float fmax) , ')'
		value: Float infinity
]

{ #category : 'tests' }
KaleidoscopeSessionTest >> testOrcDisabledByEnvironmentDisablesAutoOrcExecutionAndPreservesCleanFallback [

	| envDisabledEngine disabledSession res liveSession |
	envDisabledEngine := KaleidoscopeMockLegacyOrcEngine new
		                     available: true;
		                     enabled: false;
		                     invokeSupported: true;
		                     orcDisabled: true;
		                     yourself.
	disabledSession := KaleidoscopeSession new.
	disabledSession engine: envDisabledEngine.
	self deny: disabledSession isOrcExecutionAvailable.
	self assert: disabledSession effectiveBackend equals: #interpreter.
	res := disabledSession evaluate: 'def add1(x) x + 1; add1(41)'.
	self assert: res value equals: 42.0.
	self assert: res backendUsed equals: #interpreter.
	self deny: envDisabledEngine isEnabled.

	liveSession := KaleidoscopeSession new.
	self
		assert: liveSession isOrcExecutionAvailable
		equals: (LLVMOrcEngine isAvailable and: [
				 LLVMOrcEngine default isOrcDisabledByEnvironment not and: [
					 LLVMOrcEngine default isInvokePrimitiveUnitSupported ] ]).
	self
		assert: liveSession effectiveBackend
		equals: (liveSession isOrcExecutionAvailable
				 ifTrue: [ #orc ]
				 ifFalse: [ #interpreter ])
]















