Class {
	#name : 'KaleidoscopeLexerTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'tests' }
KaleidoscopeLexerTest >> testTokenizesAllKeywordsIdentifiersAndTrackingLocations [

	| src tokens kinds lexemes |
	src := 'def extern if then else' , String lf , '  for in binary unary var my_c_func1 x2'.
	tokens := KaleidoscopeLexer tokenize: src.
	kinds := tokens collect: #kind.
	self
		assert: kinds
		equals: #( #def #extern #if #then #else #for #in #binary #unary #var #identifier #identifier #eof ).
	lexemes := tokens allButLast collect: #lexeme.
	self
		assert: lexemes
		equals: #( 'def' 'extern' 'if' 'then' 'else' 'for' 'in' 'binary' 'unary' 'var' 'my_c_func1' 'x2' ).
	self assert: tokens first location line equals: 1.
	self assert: tokens first location column equals: 1.
	self assert: (tokens at: 2) location line equals: 1.
	self assert: (tokens at: 2) location column equals: 5.
	self assert: (tokens at: 6) location line equals: 2.
	self assert: (tokens at: 6) location column equals: 3.
	self assert: (tokens at: 11) location line equals: 2.
	self assert: (tokens at: 11) location column equals: 27.
	self assert: tokens last isEOF
]

{ #category : 'tests' }
KaleidoscopeLexerTest >> testSkipsHashCommentsAcrossLinesAndPreservesLineColumn [

	| src tokens |
	src := '# leading comment' , String lf
		, 'def # trailing comment' , String crlf
		, '  foo # cr comment' , String cr
		, '    bar # eof comment without newline'.
	tokens := KaleidoscopeLexer tokenize: src.
	self assert: (tokens collect: #kind) equals: #( #def #identifier #identifier #eof ).
	self assert: (tokens first location) equals: (KaleidoscopeSourceLocation line: 2 column: 1).
	self assert: (tokens second location) equals: (KaleidoscopeSourceLocation line: 3 column: 3).
	self assert: (tokens third location) equals: (KaleidoscopeSourceLocation line: 4 column: 5)
]

{ #category : 'tests' }
KaleidoscopeLexerTest >> testTokenizesNumbersAndRejectsMalformedMultiDotOrStandaloneDot [

	| tokens caughtMulti caughtDot caughtCtrl |
	tokens := KaleidoscopeLexer tokenize: '42 3.14 .5 12. 0.0'.
	self assert: (tokens allButLast collect: #kind) equals: #( #number #number #number #number #number ).
	self assert: (tokens allButLast collect: #numberValue) equals: #( 42.0 3.14 0.5 12.0 0.0 ).
	self assert: (tokens third location) equals: (KaleidoscopeSourceLocation line: 1 column: 9).

	caughtMulti := nil.
	[ KaleidoscopeLexer tokenize: '42' , String lf , '   1.2.3' ]
		on: KaleidoscopeSyntaxError
		do: [ :ex | caughtMulti := ex ].
	self assert: caughtMulti notNil.
	self assert: caughtMulti location equals: (KaleidoscopeSourceLocation line: 2 column: 4).

	caughtDot := nil.
	[ KaleidoscopeLexer tokenize: '  .' ]
		on: KaleidoscopeSyntaxError
		do: [ :ex | caughtDot := ex ].
	self assert: caughtDot notNil.
	self assert: caughtDot location equals: (KaleidoscopeSourceLocation line: 1 column: 3).

	caughtCtrl := nil.
	[ KaleidoscopeLexer tokenize: 'x ' , (String with: (Character value: 7)) ]
		on: KaleidoscopeSyntaxError
		do: [ :ex | caughtCtrl := ex ].
	self assert: caughtCtrl notNil.
	self assert: caughtCtrl location equals: (KaleidoscopeSourceLocation line: 1 column: 3)
]

{ #category : 'tests' }
KaleidoscopeLexerTest >> testLexesEveryOperatorAndDelimiterAsSingleCharacterToken [

	| tokens compound |
	tokens := KaleidoscopeLexer tokenize: '+ - * / < > = ! : | & % ^ ~ ? @ ( ) , ;'.
	self assert: (tokens allButLast allSatisfy: #isOperator).
	self
		assert: (tokens allButLast collect: #lexeme)
		equals: #( '+' '-' '*' '/' '<' '>' '=' '!' ':' '|' '&' '%' '^' '~' '?' '@' '(' ')' ',' ';' ).

	compound := KaleidoscopeLexer tokenize: '!!x <= --y'.
	self
		assert: (compound allButLast collect: #lexeme)
		equals: #( '!' '!' 'x' '<' '=' '-' '-' 'y' ).
	self assert: (compound first isOperator: '!')
]



