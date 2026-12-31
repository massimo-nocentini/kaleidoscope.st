Class {
	#name : 'KaleidoscopeCodegenTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'tests' }
KaleidoscopeCodegenTest >> testEmitsMangledUserFunctionsHexFloatConstantsAndArithmeticIR [

	| mod ir |
	mod := KaleidoscopeCodegen compileScriptToModule:
		'extern sin(x);' , String lf
		, 'def exp(x) -x + 41.0 * 2.0 / 4.0 < 100.0;' , String lf
		, 'def memset(a b c) a - b + c;' , String lf
		, 'sin(1.5) + exp(0.0) + memset(1, 2, 3)'.
	ir := mod printIR.

	"C1: user functions always emit under @kal.fn.*, never raw @exp or @memset; extern keeps raw @sin"
	self assert: (ir includesSubstring: 'declare double @sin(double)').
	self assert: (ir includesSubstring: 'define double @kal.fn.exp(double %x)').
	self assert: (ir includesSubstring: 'define double @kal.fn.memset(double %a, double %b, double %c)').
	self assert: (ir includesSubstring: 'define double @kal.fn.__anon_expr()').
	self deny: (ir includesSubstring: 'define double @exp(').
	self deny: (ir includesSubstring: 'define double @memset(').

	"L4 & L5: IEEE-754 hex float literals, entry allocas, arithmetic/fcmp instructions, and !llvmir.orc.extern_c"
	self assert: (ir includesSubstring: '= alloca double, align 8').
	self assert: (ir includesSubstring: '0x4044800000000000'). "41.0"
	self assert: (ir includesSubstring: 'fsub double 0x0000000000000000,').
	self assert: (ir includesSubstring: '= fadd double ').
	self assert: (ir includesSubstring: '= fmul double ').
	self assert: (ir includesSubstring: '= fdiv double ').
	self assert: (ir includesSubstring: '= fcmp ult double ').
	self assert: (ir includesSubstring: '= uitofp i1 ').
	self assert: (ir includesSubstring: '!llvmir.orc.extern_c = !{!')
]

{ #category : 'tests' }
KaleidoscopeCodegenTest >> testValidatesUndefinedVariablesFunctionsArityAndInvalidAssignmentTarget [

	| assignErr earlierExprErr arityErr undefFnErr |
	"H9: a = b = 3 parses left-associatively as (a = b) = 3 and fails cleanly with destination message"
	assignErr := nil.
	[ KaleidoscopeCodegen compileScriptToModule: 'def f(a b) a = b = 3' ]
		on: KaleidoscopeCodegenError
		do: [ :ex | assignErr := ex ].
	self assert: assignErr notNil.
	self assert: (assignErr messageText includesSubstring: 'destination of ''='' must be a variable').

	"Earlier top-level expression in a multi-expression script must also be codegen-validated, never silently dropped"
	earlierExprErr := nil.
	[ KaleidoscopeCodegen compileScriptToModule: 'missing_var + 1; 42' ]
		on: KaleidoscopeCodegenError
		do: [ :ex | earlierExprErr := ex ].
	self assert: earlierExprErr notNil.
	self assert: earlierExprErr location equals: (KaleidoscopeSourceLocation line: 1 column: 1).

	arityErr := nil.
	[ KaleidoscopeCodegen compileScriptToModule: 'def add2(a b) a + b;' , String lf , '  add2(1)' ]
		on: KaleidoscopeCodegenError
		do: [ :ex | arityErr := ex ].
	self assert: arityErr notNil.
	self assert: arityErr location equals: (KaleidoscopeSourceLocation line: 2 column: 3).

	undefFnErr := nil.
	[ KaleidoscopeCodegen compileScriptToModule: 'no_such_fn(1, 2)' ]
		on: KaleidoscopeCodegenError
		do: [ :ex | undefFnErr := ex ].
	self assert: undefFnErr notNil.
	self assert: (undefFnErr messageText includesSubstring: 'no_such_fn')
]

{ #category : 'tests' }
KaleidoscopeCodegenTest >> testEmitsIfThenElseWithNestedBranchesAndCorrectIncomingPhiBlocks [

	| mod fn outerPhiLine |
	mod := KaleidoscopeCodegen compileScriptToModule:
		'def classify(x) if x < 0 then (if x < -10 then 1 else 2) else (if x < 10 then 3 else 4)'.
	fn := mod functions first.
	self assert: (mod printIR includesSubstring: '= fcmp one double ').
	outerPhiLine := fn blocks last instructions first.
	self assert: (outerPhiLine includesSubstring: '= phi double ').
	"Outer phi in ifcont must reference the two nested %ifcont.<n> blocks, NOT %then or %else"
	self assert: (outerPhiLine includesSubstring: '%ifcont.').
	self deny: (outerPhiLine includesSubstring: '%then ]').
	self deny: (outerPhiLine includesSubstring: '%else ]')
]

{ #category : 'tests' }
KaleidoscopeCodegenTest >> testEmitsForLoopInExactUpstreamOrderAndSequentialVarInShadowing [

	| mod fn loopBlk cmpIdx addIdx varMod varFn entryIns |
	mod := KaleidoscopeCodegen compileScriptToModule:
		'extern sink(x); def run(n) for i = 0, i < n, 1 in sink(i)'.
	fn := mod functions first.
	loopBlk := fn blocks detect: [ :b | b name = 'loop' ].
	"H9: endExpr (fcmp ult for i < n) MUST be emitted BEFORE nextVar (fadd curVar, stepVal)"
	cmpIdx := loopBlk instructions findFirst: [ :ins | ins includesSubstring: 'fcmp ult double' ].
	addIdx := loopBlk instructions findFirst: [ :ins | ins includesSubstring: 'fadd double' ].
	self assert: cmpIdx > 0.
	self assert: addIdx > cmpIdx.

	"L1: duplicate var bindings (var a = 10, a = a + 5 in a) must restore original parameter alloca after var/in"
	varMod := KaleidoscopeCodegen compileScriptToModule:
		'def shadow_test(a) (var a = 10, a = a + 5 in a) + a'.
	varFn := varMod functions first.
	entryIns := varFn blocks first instructions.
	self assert: ((entryIns select: [ :ins | ins includesSubstring: '= alloca double' ]) size) equals: 3.
	self assert: (entryIns anySatisfy: [ :ins | ins includesSubstring: 'store double %a, ptr %a.0,' ]).
	self assert: ((entryIns select: [ :ins | ins includesSubstring: 'load double, ptr %a.0,' ]) size) equals: 1
]

{ #category : 'tests' }
KaleidoscopeCodegenTest >> testResolvesBuiltInVsUserDefinedUnaryAndBinaryOperators [

	| mod ir anonFn anonIr |
	mod := KaleidoscopeCodegen compileScriptToModule:
		'def unary!(v) if v then 0 else 1;' , String lf
		, 'def unary-(v) v + 100;' , String lf
		, 'def binary : 1 (x y) y;' , String lf
		, 'def binary / 40 (x y) x * y;' , String lf
		, '!0 : (-5 + 10 / 2)'.
	ir := mod printIR.
	self assert: (ir includesSubstring: 'define double @"kal.fn.unary!"(').
	self assert: (ir includesSubstring: 'define double @"kal.fn.binary:"(').

	anonFn := mod functions detect: [ :f | f name = 'kal.fn.__anon_expr' ].
	anonIr := String lf join: anonFn blocks first instructions.
	"H9: built-in + STILL emits fadd (never calls kal.fn.binary+), while / and unary - and ! and : call user functions"
	self assert: (anonIr includesSubstring: '= fadd double ').
	self deny: (anonIr includesSubstring: 'kal.fn.binary+').
	self assert: (anonIr includesSubstring: 'call double @"kal.fn.unary!"(').
	self assert: (anonIr includesSubstring: 'call double @kal.fn.unary-(').
	self assert: (anonIr includesSubstring: 'call double @"kal.fn.binary:"(').
	self assert: (anonIr includesSubstring: 'call double @"kal.fn.binary/"(').

	self
		should: [ KaleidoscopeCodegen compileScriptToModule: '~5' ]
		raise: KaleidoscopeCodegenError
]




