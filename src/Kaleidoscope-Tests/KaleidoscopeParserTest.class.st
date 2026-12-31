Class {
	#name : 'KaleidoscopeParserTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'tests' }
KaleidoscopeParserTest >> testParsesPrimaryNumbersVariablesParenthesesAndCalls [

	| nodes fn call arg0 arg1 arg2 caught |
	nodes := KaleidoscopeParser parseScript: 'foo((42), bar(), baz(x, 3.5))'.
	self assert: nodes size equals: 1.
	fn := nodes first.
	self assert: (fn isKindOf: KaleidoscopeFunctionNode).
	self assert: fn isAnonymous.
	self assert: fn prototype name equals: '__anon_expr'.
	self assert: fn prototype arity equals: 0.

	call := fn body.
	self assert: (call isKindOf: KaleidoscopeCallExprNode).
	self assert: call callee equals: 'foo'.
	self assert: call location equals: (KaleidoscopeSourceLocation line: 1 column: 1).
	self assert: call arguments size equals: 3.

	arg0 := call arguments first.
	self assert: (arg0 isKindOf: KaleidoscopeNumberExprNode).
	self assert: arg0 value equals: 42.0.

	arg1 := call arguments second.
	self assert: (arg1 isKindOf: KaleidoscopeCallExprNode).
	self assert: arg1 callee equals: 'bar'.
	self assert: arg1 arguments isEmpty.

	arg2 := call arguments third.
	self assert: (arg2 isKindOf: KaleidoscopeCallExprNode).
	self assert: arg2 callee equals: 'baz'.
	self assert: (arg2 arguments first isKindOf: KaleidoscopeVariableExprNode).
	self assert: arg2 arguments first name equals: 'x'.
	self assert: arg2 arguments second value equals: 3.5.

	caught := nil.
	[ KaleidoscopeParser parseScript: 'foo(1, 2' ]
		on: KaleidoscopeSyntaxError
		do: [ :ex | caught := ex ].
	self assert: caught notNil
]

{ #category : 'tests' }
KaleidoscopeParserTest >> testParsesBuiltInBinaryPrecedenceAndLeftAssociativeAssignment [

	| expr assign |
	expr := (KaleidoscopeParser parseScript: '1 + 2 * 3 - 4 / 2 < 10') first body.
	self assert: (expr isKindOf: KaleidoscopeBinaryExprNode).
	self assert: expr operator equals: '<'.
	self assert: expr rhs value equals: 10.0.
	self assert: expr lhs operator equals: '-'.
	self assert: expr lhs lhs operator equals: '+'.
	self assert: expr lhs lhs rhs operator equals: '*'.
	self assert: expr lhs rhs operator equals: '/'.

	assign := (KaleidoscopeParser parseScript: 'a = b = 3') first body.
	self assert: (assign isKindOf: KaleidoscopeBinaryExprNode).
	self assert: assign operator equals: '='.
	self assert: (assign lhs isKindOf: KaleidoscopeBinaryExprNode).
	self assert: assign lhs operator equals: '='.
	self assert: assign lhs lhs name equals: 'a'.
	self assert: assign lhs rhs name equals: 'b'.
	self assert: assign rhs value equals: 3.0
]

{ #category : 'tests' }
KaleidoscopeParserTest >> testParsesDefExternAndMultiStatementScriptWithOptionalSemicolons [

	| src nodes ext defFn topFn |
	src := 'extern atan2(y x);' , String lf
		, 'def hypot_sq(a b) a * a + b * b' , String lf
		, 'hypot_sq(3, 4);'.
	nodes := KaleidoscopeParser parseScript: src.
	self assert: nodes size equals: 3.

	ext := nodes first.
	self assert: ext isPrototypeNode.
	self assert: ext name equals: 'atan2'.
	self assert: ext argumentNames equals: #( 'y' 'x' ).

	defFn := nodes second.
	self assert: defFn isFunctionNode.
	self deny: defFn isAnonymous.
	self assert: defFn name equals: 'hypot_sq'.
	self assert: defFn prototype argumentNames equals: #( 'a' 'b' ).
	self assert: defFn body operator equals: '+'.

	topFn := nodes third.
	self assert: topFn isFunctionNode.
	self assert: topFn isAnonymous.
	self assert: topFn body callee equals: 'hypot_sq'
]

{ #category : 'tests' }
KaleidoscopeParserTest >> testParsesIfThenElseForInAndVarInExpressions [

	| ifNode forNoStep forWithStep varNode |
	ifNode := (KaleidoscopeParser parseScript: 'if x < 3 then 1 else fib(x - 1)') first body.
	self assert: (ifNode isKindOf: KaleidoscopeIfExprNode).
	self assert: ifNode conditionExpr operator equals: '<'.
	self assert: ifNode thenExpr value equals: 1.0.
	self assert: ifNode elseExpr callee equals: 'fib'.

	forNoStep := (KaleidoscopeParser parseScript: 'for i = 1, i < n in acc = acc + i') first body.
	self assert: (forNoStep isKindOf: KaleidoscopeForExprNode).
	self assert: forNoStep variableName equals: 'i'.
	self assert: forNoStep startExpr value equals: 1.0.
	self assert: forNoStep endExpr operator equals: '<'.
	self assert: forNoStep stepExpr isNil.
	self assert: forNoStep bodyExpr operator equals: '='.

	forWithStep := (KaleidoscopeParser parseScript: 'for i = 0, i < 10, 2 in putchard(42)') first body.
	self assert: forWithStep stepExpr value equals: 2.0.

	varNode := (KaleidoscopeParser parseScript: 'var a = 1, b, c = a + 2 in a + b + c') first body.
	self assert: (varNode isKindOf: KaleidoscopeVarInExprNode).
	self assert: varNode bindings size equals: 3.
	self assert: varNode bindings first key equals: 'a'.
	self assert: varNode bindings first value value equals: 1.0.
	self assert: varNode bindings second key equals: 'b'.
	self assert: varNode bindings second value isNil.
	self assert: varNode bindings third key equals: 'c'.
	self assert: varNode bindings third value operator equals: '+'.
	self assert: varNode bodyExpr operator equals: '+'
]

{ #category : 'tests' }
KaleidoscopeParserTest >> testParsesUserUnaryAndBinaryOperatorsWithDefaultPrecedenceAndAtomicRollback [

	| parser nodes unaryDef seqDef defaultPrecDef chained expr |
	parser := KaleidoscopeParser new.
	nodes := parser parseScript:
		'def unary!(v) if v then 0 else 1;' , String lf
		, 'def binary : 1 (x y) y;' , String lf
		, 'def binary % (a b) a + b;' , String lf
		, '!!x : - -y + z % w'.
	self assert: nodes size equals: 4.

	unaryDef := nodes first.
	self assert: unaryDef prototype isUnaryOp.
	self assert: unaryDef prototype name equals: 'unary!'.
	self assert: unaryDef prototype operatorChar equals: '!'.

	seqDef := nodes second.
	self assert: seqDef prototype isBinaryOp.
	self assert: seqDef prototype name equals: 'binary:'.
	self assert: seqDef prototype precedence equals: 1.

	defaultPrecDef := nodes third.
	self assert: defaultPrecDef prototype isBinaryOp.
	self assert: defaultPrecDef prototype name equals: 'binary%'.
	self assert: defaultPrecDef prototype precedence equals: 30.

	expr := nodes fourth body.
	self assert: expr operator equals: ':'.
	chained := expr lhs.
	self assert: (chained isKindOf: KaleidoscopeUnaryExprNode).
	self assert: chained operator equals: '!'.
	self assert: (chained operand isKindOf: KaleidoscopeUnaryExprNode).
	self assert: chained operand operator equals: '!'.
	"Default precedence 30 binds % tighter than + (20)"
	self assert: expr rhs operator equals: '+'.
	self assert: expr rhs lhs operator equals: '-'.
	self assert: expr rhs lhs operand operator equals: '-'.
	self assert: expr rhs rhs operator equals: '%'.

	"Validation: precedence outside 1..100 and wrong arities raise KaleidoscopeSyntaxError"
	self should: [ KaleidoscopeParser parseScript: 'def binary @ 0 (a b) a' ] raise: KaleidoscopeSyntaxError.
	self should: [ KaleidoscopeParser parseScript: 'def binary @ 101 (a b) a' ] raise: KaleidoscopeSyntaxError.
	self should: [ KaleidoscopeParser parseScript: 'def binary @ -5 (a b) a' ] raise: KaleidoscopeSyntaxError.
	self should: [ KaleidoscopeParser parseScript: 'def binary @ 10 (a) a' ] raise: KaleidoscopeSyntaxError.
	self should: [ KaleidoscopeParser parseScript: 'def unary~ (a b) a' ] raise: KaleidoscopeSyntaxError.

	"M9 Atomic rollback: failed def binary restores parser binaryPrecedence completely"
	self assert: (parser binaryPrecedence at: '%') equals: 30.
	self
		should: [ parser parseScript: 'def binary % 5 (a b) (' ]
		raise: KaleidoscopeSyntaxError.
	self assert: (parser binaryPrecedence at: '%') equals: 30.
	self deny: (parser binaryPrecedence includesKey: '$').
	self
		should: [ parser parseScript: 'def binary $ 55 (a b) a + b; def binary ^ 15 (a b) (' ]
		raise: KaleidoscopeSyntaxError.
	self deny: (parser binaryPrecedence includesKey: '$').
	self deny: (parser binaryPrecedence includesKey: '^')
]




