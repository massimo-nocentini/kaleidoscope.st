"
I parse Kaleidoscope source code into `KaleidoscopeASTNode` trees using recursive descent and operator-precedence climbing.
"
Class {
	#name : 'KaleidoscopeParser',
	#superclass : 'Object',
	#instVars : [
		'lexer',
		'currentToken',
		'binaryPrecedence'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'defaults' }
KaleidoscopeParser class >> defaultBinaryPrecedence [

	^ Dictionary new
		  at: '=' put: 2;
		  at: '<' put: 10;
		  at: '+' put: 20;
		  at: '-' put: 20;
		  at: '*' put: 40;
		  at: '/' put: 40;
		  yourself
]

{ #category : 'defaults' }
KaleidoscopeParser class >> protectedBuiltInBinaryOperators [

	^ #( '=' '<' '+' '-' '*' )
]

{ #category : 'parsing' }
KaleidoscopeParser class >> parseScript: aSourceString [

	^ self new parseScript: aSourceString
]

{ #category : 'private' }
KaleidoscopeParser >> advance [

	currentToken := lexer nextToken.
	^ currentToken
]

{ #category : 'accessing' }
KaleidoscopeParser >> binaryPrecedence [

	^ binaryPrecedence
]

{ #category : 'accessing' }
KaleidoscopeParser >> binaryPrecedence: aDictionary [

	binaryPrecedence := aDictionary
]

{ #category : 'accessing' }
KaleidoscopeParser >> currentToken [

	^ currentToken
]

{ #category : 'private' }
KaleidoscopeParser >> currentTokenPrecedence [

	(currentToken isOperator and: [ currentToken isDelimiterOperator not ])
		ifFalse: [ ^ -1 ].
	^ binaryPrecedence at: currentToken lexeme ifAbsent: [ -1 ]
]

{ #category : 'private' }
KaleidoscopeParser >> expectIdentifierDescription: aDescriptionString [

	| idName |
	currentToken isIdentifier ifFalse: [
		KaleidoscopeSyntaxError
			signal: 'Expected ' , aDescriptionString , ', got ' , currentToken lexeme printString
			at: currentToken location ].
	idName := currentToken lexeme.
	self advance.
	^ idName
]

{ #category : 'private' }
KaleidoscopeParser >> expectKeyword: aKeywordSymbol description: aDescriptionString [

	currentToken kind == aKeywordSymbol ifFalse: [
		KaleidoscopeSyntaxError
			signal: 'Expected ' , aDescriptionString , ', got ' , currentToken lexeme printString
			at: currentToken location ].
	self advance
]

{ #category : 'private' }
KaleidoscopeParser >> expectOperator: anOperatorString description: aDescriptionString [

	(currentToken isOperator: anOperatorString) ifFalse: [
		KaleidoscopeSyntaxError
			signal: 'Expected ' , aDescriptionString , ', got ' , currentToken lexeme printString
			at: currentToken location ].
	self advance
]

{ #category : 'private' }
KaleidoscopeParser >> expectUserDefinableOperatorDescription: aDescriptionString [

	| opChar |
	(currentToken isOperator and: [ currentToken isDelimiterOperator not ]) ifFalse: [
		KaleidoscopeSyntaxError
			signal: 'Expected ' , aDescriptionString
			at: currentToken location ].
	opChar := currentToken lexeme.
	self advance.
	^ opChar
]

{ #category : 'initialization' }
KaleidoscopeParser >> initialize [

	super initialize.
	binaryPrecedence := self class defaultBinaryPrecedence
]

{ #category : 'private' }
KaleidoscopeParser >> parseBinOpRHS: exprPrecInteger lhs: initialLhsNode [

	| lhs |
	lhs := initialLhsNode.
	[ true ] whileTrue: [
		| tokPrec binOp opLoc rhs nextPrec |
		tokPrec := self currentTokenPrecedence.
		tokPrec < exprPrecInteger ifTrue: [ ^ lhs ].
		binOp := currentToken lexeme.
		opLoc := currentToken location.
		self advance.
		rhs := self parseUnary.
		nextPrec := self currentTokenPrecedence.
		tokPrec < nextPrec ifTrue: [
			rhs := self parseBinOpRHS: tokPrec + 1 lhs: rhs ].
		lhs := KaleidoscopeBinaryExprNode
			       operator: binOp
			       lhs: lhs
			       rhs: rhs
			       at: opLoc ].
	^ lhs
]

{ #category : 'private' }
KaleidoscopeParser >> parseBinaryPrototypeAt: aLocation [

	| opLoc opChar prec args |
	self expectKeyword: #binary description: '''binary'''.
	opLoc := currentToken location.
	opChar := self expectUserDefinableOperatorDescription: 'binary operator in prototype'.
	(self class protectedBuiltInBinaryOperators includes: opChar) ifTrue: [
		KaleidoscopeSyntaxError
			signal: 'Cannot redefine built-in binary operator ' , opChar printString
			at: opLoc ].
	(currentToken isOperator: '(')
		ifTrue: [ prec := 30 ]
		ifFalse: [
			| precLoc |
			precLoc := currentToken location.
			currentToken isExactIntegerLiteral ifFalse: [
				KaleidoscopeSyntaxError
					signal: 'Expected integer binary precedence between 1 and 100'
					at: precLoc ].
			prec := currentToken lexeme asInteger.
			(prec between: 1 and: 100) ifFalse: [
				KaleidoscopeSyntaxError
					signal: 'Binary precedence must be between 1 and 100, got ' , prec asString
					at: precLoc ].
			self advance ].
	args := self parsePrototypeParameterList.
	args size = 2 ifFalse: [
		KaleidoscopeSyntaxError
			signal: 'Binary operator prototype must declare exactly 2 arguments'
			at: aLocation ].
	^ KaleidoscopePrototypeNode
		  binaryOperator: opChar
		  precedence: prec
		  argumentNames: args
		  at: aLocation
]

{ #category : 'private' }
KaleidoscopeParser >> parseDefinition [

	| loc proto body savedPrec |
	loc := currentToken location.
	self expectKeyword: #def description: '''def'''.
	proto := self parsePrototype.
	savedPrec := binaryPrecedence copy.
	proto isBinaryOp ifTrue: [
		binaryPrecedence at: proto operatorChar put: proto precedence ].
	body := [ self parseExpression ]
		        on: Error
		        do: [ :ex |
			        binaryPrecedence := savedPrec.
			        ex pass ].
	^ KaleidoscopeFunctionNode
		  prototype: proto
		  body: body
		  at: loc
]

{ #category : 'parsing' }
KaleidoscopeParser >> parseExpression [

	| lhs |
	lhs := self parseUnary.
	^ self parseBinOpRHS: 0 lhs: lhs
]

{ #category : 'private' }
KaleidoscopeParser >> parseExtern [

	self expectKeyword: #extern description: '''extern'''.
	^ self parsePrototype
]

{ #category : 'private' }
KaleidoscopeParser >> parseForExpr [

	| loc varName startExpr endExpr stepExpr bodyExpr |
	loc := currentToken location.
	self expectKeyword: #for description: '''for'''.
	varName := self expectIdentifierDescription: 'identifier after ''for'''.
	self expectOperator: '=' description: '''='' after ''for'' variable'.
	startExpr := self parseExpression.
	self expectOperator: ',' description: ''','' after ''for'' start value'.
	endExpr := self parseExpression.
	stepExpr := (currentToken isOperator: ',')
		            ifTrue: [
			            self advance.
			            self parseExpression ]
		            ifFalse: [ nil ].
	self expectKeyword: #in description: '''in'' after ''for'''.
	bodyExpr := self parseExpression.
	^ KaleidoscopeForExprNode
		  variableName: varName
		  start: startExpr
		  end: endExpr
		  step: stepExpr
		  body: bodyExpr
		  at: loc
]

{ #category : 'private' }
KaleidoscopeParser >> parseIdentifierOrCall [

	| idName loc args |
	idName := currentToken lexeme.
	loc := currentToken location.
	self advance.
	(currentToken isOperator: '(') ifFalse: [
		^ KaleidoscopeVariableExprNode name: idName at: loc ].
	self advance.
	args := OrderedCollection new.
	(currentToken isOperator: ')') ifFalse: [
		| more |
		more := true.
		[ more ] whileTrue: [
			args add: self parseExpression.
			(currentToken isOperator: ')')
				ifTrue: [ more := false ]
				ifFalse: [
					(currentToken isOperator: ',')
						ifTrue: [ self advance ]
						ifFalse: [
							KaleidoscopeSyntaxError
								signal: 'Expected '')'' or '','' in argument list'
								at: currentToken location ] ] ] ].
	self advance.
	^ KaleidoscopeCallExprNode
		  callee: idName
		  arguments: args
		  at: loc
]

{ #category : 'private' }
KaleidoscopeParser >> parseIfExpr [

	| loc condExpr thenExpr elseExpr |
	loc := currentToken location.
	self expectKeyword: #if description: '''if'''.
	condExpr := self parseExpression.
	self expectKeyword: #then description: '''then'''.
	thenExpr := self parseExpression.
	self expectKeyword: #else description: '''else'''.
	elseExpr := self parseExpression.
	^ KaleidoscopeIfExprNode
		  condition: condExpr
		  then: thenExpr
		  else: elseExpr
		  at: loc
]

{ #category : 'private' }
KaleidoscopeParser >> parseNumberExpr [

	| node |
	node := KaleidoscopeNumberExprNode
		        value: currentToken numberValue
		        at: currentToken location.
	self advance.
	^ node
]

{ #category : 'private' }
KaleidoscopeParser >> parseParenExpr [

	| expr |
	self advance.
	expr := self parseExpression.
	self expectOperator: ')' description: ''')'''.
	^ expr
]

{ #category : 'private' }
KaleidoscopeParser >> parsePrimary [

	currentToken isIdentifier ifTrue: [ ^ self parseIdentifierOrCall ].
	currentToken isNumber ifTrue: [ ^ self parseNumberExpr ].
	(currentToken isOperator: '(') ifTrue: [ ^ self parseParenExpr ].
	currentToken kind == #if ifTrue: [ ^ self parseIfExpr ].
	currentToken kind == #for ifTrue: [ ^ self parseForExpr ].
	currentToken kind == #var ifTrue: [ ^ self parseVarInExpr ].
	KaleidoscopeSyntaxError
		signal: 'Unexpected token ' , currentToken lexeme printString , ' when expecting an expression'
		at: currentToken location
]

{ #category : 'private' }
KaleidoscopeParser >> parsePrototype [

	| loc fnName args |
	loc := currentToken location.
	currentToken kind == #unary ifTrue: [ ^ self parseUnaryPrototypeAt: loc ].
	currentToken kind == #binary ifTrue: [ ^ self parseBinaryPrototypeAt: loc ].
	fnName := self expectIdentifierDescription: 'function name in prototype'.
	args := self parsePrototypeParameterList.
	^ KaleidoscopePrototypeNode
		  normalNamed: fnName
		  argumentNames: args
		  at: loc
]

{ #category : 'private' }
KaleidoscopeParser >> parsePrototypeParameterList [

	| args |
	self expectOperator: '(' description: '''('' in prototype'.
	args := OrderedCollection new.
	[ currentToken isIdentifier ] whileTrue: [
		args add: currentToken lexeme.
		self advance ].
	self expectOperator: ')' description: ''')'' in prototype'.
	^ args asArray
]

{ #category : 'parsing' }
KaleidoscopeParser >> parseScript: aSourceString [

	| savedPrecedence items |
	savedPrecedence := binaryPrecedence copy.
	^ [
		  lexer := KaleidoscopeLexer on: aSourceString.
		  self advance.
		  items := OrderedCollection new.
		  [
			  [ currentToken isOperator: ';' ] whileTrue: [ self advance ].
			  currentToken isEOF ]
			  whileFalse: [
				  items add: self parseTopLevelItem.
				  [ currentToken isOperator: ';' ] whileTrue: [ self advance ] ].
		  items asArray ]
		  on: Error
		  do: [ :ex |
			  binaryPrecedence := savedPrecedence.
			  ex pass ]
]

{ #category : 'private' }
KaleidoscopeParser >> parseTopLevelItem [

	currentToken kind == #def ifTrue: [ ^ self parseDefinition ].
	currentToken kind == #extern ifTrue: [ ^ self parseExtern ].
	^ self parseTopLevelExpr
]

{ #category : 'private' }
KaleidoscopeParser >> parseUnary [

	| opChar loc operand |
	(currentToken isOperator and: [ currentToken isDelimiterOperator not ])
		ifFalse: [ ^ self parsePrimary ].
	opChar := currentToken lexeme.
	loc := currentToken location.
	self advance.
	operand := self parseUnary.
	^ KaleidoscopeUnaryExprNode
		  operator: opChar
		  operand: operand
		  at: loc
]

{ #category : 'private' }
KaleidoscopeParser >> parseUnaryPrototypeAt: aLocation [

	| opChar args |
	self expectKeyword: #unary description: '''unary'''.
	opChar := self expectUserDefinableOperatorDescription: 'unary operator in prototype'.
	args := self parsePrototypeParameterList.
	args size = 1 ifFalse: [
		KaleidoscopeSyntaxError
			signal: 'Unary operator prototype must declare exactly 1 argument'
			at: aLocation ].
	^ KaleidoscopePrototypeNode
		  unaryOperator: opChar
		  argumentNames: args
		  at: aLocation
]

{ #category : 'private' }
KaleidoscopeParser >> parseVarInExpr [

	| loc bindings more bodyExpr |
	loc := currentToken location.
	self expectKeyword: #var description: '''var'''.
	bindings := OrderedCollection new.
	more := true.
	[ more ] whileTrue: [
		bindings add: self parseSingleVarBinding.
		(currentToken isOperator: ',')
			ifTrue: [ self advance ]
			ifFalse: [ more := false ] ].
	self expectKeyword: #in description: '''in'' after ''var'''.
	bodyExpr := self parseExpression.
	^ KaleidoscopeVarInExprNode
		  bindings: bindings
		  body: bodyExpr
		  at: loc
]

{ #category : 'private' }
KaleidoscopeParser >> parseSingleVarBinding [

	| varName initExpr |
	varName := self expectIdentifierDescription: 'identifier after ''var'''.
	initExpr := (currentToken isOperator: '=')
		            ifTrue: [
			            self advance.
			            self parseExpression ]
		            ifFalse: [ nil ].
	^ varName -> initExpr
]

{ #category : 'private' }
KaleidoscopeParser >> parseTopLevelExpr [

	| loc expr |
	loc := currentToken location.
	expr := self parseExpression.
	^ KaleidoscopeFunctionNode anonymousBody: expr at: loc
]
