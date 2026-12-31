"
I scan Kaleidoscope source code into `KaleidoscopeToken` instances with exact 1-based `line:column` source locations.
"
Class {
	#name : 'KaleidoscopeLexer',
	#superclass : 'Object',
	#instVars : [
		'source',
		'sourceSize',
		'position',
		'line',
		'column'
	],
	#classVars : [
		'Keywords'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'accessing' }
KaleidoscopeLexer class >> keywords [

	^ Keywords ifNil: [
		  Keywords := Dictionary new
			              at: 'def' put: #def;
			              at: 'extern' put: #extern;
			              at: 'if' put: #if;
			              at: 'then' put: #then;
			              at: 'else' put: #else;
			              at: 'for' put: #for;
			              at: 'in' put: #in;
			              at: 'binary' put: #binary;
			              at: 'unary' put: #unary;
			              at: 'var' put: #var;
			              yourself ]
]

{ #category : 'instance creation' }
KaleidoscopeLexer class >> on: aSourceString [

	^ self new
		  initializeOn: aSourceString;
		  yourself
]

{ #category : 'lexing' }
KaleidoscopeLexer class >> tokenize: aSourceString [

	^ (self on: aSourceString) tokenizeAll
]

{ #category : 'private' }
KaleidoscopeLexer >> advanceChar [

	| ch |
	position > sourceSize ifTrue: [ ^ nil ].
	ch := source at: position.
	position := position + 1.
	ch == Character cr
		ifTrue: [
			(position <= sourceSize and: [ (source at: position) == Character lf ])
				ifTrue: [ position := position + 1 ].
			line := line + 1.
			column := 1 ]
		ifFalse: [
			ch == Character lf
				ifTrue: [
					line := line + 1.
					column := 1 ]
				ifFalse: [ column := column + 1 ] ].
	^ ch
]

{ #category : 'private' }
KaleidoscopeLexer >> currentChar [

	position > sourceSize ifTrue: [ ^ nil ].
	^ source at: position
]

{ #category : 'private' }
KaleidoscopeLexer >> currentLocation [

	^ KaleidoscopeSourceLocation
		  line: line
		  column: column
		  offset: position
]

{ #category : 'initialization' }
KaleidoscopeLexer >> initializeOn: aSourceString [

	source := (aSourceString ifNil: [ '' ]) asString.
	sourceSize := source size.
	position := 1.
	line := 1.
	column := 1
]

{ #category : 'private' }
KaleidoscopeLexer >> isAsciiAlpha: aCharacter [

	| code |
	aCharacter ifNil: [ ^ false ].
	code := aCharacter asciiValue.
	^ (code between: 65 and: 90) or: [ code between: 97 and: 122 ]
]

{ #category : 'private' }
KaleidoscopeLexer >> isAsciiDigit: aCharacter [

	aCharacter ifNil: [ ^ false ].
	^ aCharacter asciiValue between: 48 and: 57
]

{ #category : 'private' }
KaleidoscopeLexer >> isIdentifierBodyChar: aCharacter [

	^ (self isAsciiAlpha: aCharacter)
		  or: [ (self isAsciiDigit: aCharacter) or: [ aCharacter == $_ ] ]
]

{ #category : 'private' }
KaleidoscopeLexer >> isNewlineChar: aCharacter [

	^ aCharacter == Character lf or: [ aCharacter == Character cr ]
]

{ #category : 'private' }
KaleidoscopeLexer >> isSingleCharOperator: aCharacter [

	| code |
	aCharacter ifNil: [ ^ false ].
	code := aCharacter asciiValue.
	(code between: 33 and: 126) ifFalse: [ ^ false ].
	^ (#( $_ $" $\ $# $. ) includes: aCharacter) not
]

{ #category : 'private' }
KaleidoscopeLexer >> isWhitespaceChar: aCharacter [

	| code |
	aCharacter ifNil: [ ^ false ].
	code := aCharacter asciiValue.
	^ code == 32 or: [ code between: 9 and: 13 ]
]

{ #category : 'lexing' }
KaleidoscopeLexer >> nextToken [

	| ch loc |
	self skipWhitespaceAndComments.
	loc := self currentLocation.
	ch := self currentChar.
	ch ifNil: [
		^ KaleidoscopeToken
			  kind: #eof
			  lexeme: ''
			  location: loc ].
	(self isAsciiAlpha: ch) ifTrue: [ ^ self scanIdentifierAt: loc ].
	((self isAsciiDigit: ch) or: [ ch == $. ]) ifTrue: [ ^ self scanNumberAt: loc ].
	(self isSingleCharOperator: ch) ifTrue: [ ^ self scanOperatorAt: loc ].
	KaleidoscopeSyntaxError
		signal: 'Invalid character ' , ch printString
		at: loc
]

{ #category : 'private' }
KaleidoscopeLexer >> scanOperatorAt: aLocation [

	| ch |
	ch := self advanceChar.
	^ KaleidoscopeToken
		  kind: #operator
		  lexeme: (String with: ch)
		  location: aLocation
]

{ #category : 'private' }
KaleidoscopeLexer >> parseFloatLexeme: aLexemeString at: aLocation [

	| normalized |
	normalized := aLexemeString.
	(normalized beginsWith: '.') ifTrue: [ normalized := '0' , normalized ].
	(normalized endsWith: '.') ifTrue: [ normalized := normalized , '0' ].
	^ [ (Float readFrom: normalized) asFloat ]
		  on: Error
		  do: [
			  KaleidoscopeSyntaxError
				  signal: 'Malformed numeric literal: ' , aLexemeString
				  at: aLocation ]
]

{ #category : 'private' }
KaleidoscopeLexer >> scanIdentifierAt: aLocation [

	| start |
	start := position.
	[ self isIdentifierBodyChar: self currentChar ] whileTrue: [ self advanceChar ].
	^ self
		  tokenForIdentifier: (source copyFrom: start to: position - 1)
		  at: aLocation
]

{ #category : 'private' }
KaleidoscopeLexer >> scanNumberAt: aLocation [

	| start dotCount digitCount lexeme |
	start := position.
	dotCount := 0.
	digitCount := 0.
	[
		| ch |
		ch := self currentChar.
		(self isAsciiDigit: ch) or: [ ch == $. ] ]
		whileTrue: [
			self currentChar == $.
				ifTrue: [ dotCount := dotCount + 1 ]
				ifFalse: [ digitCount := digitCount + 1 ].
			self advanceChar ].
	lexeme := source copyFrom: start to: position - 1.
	(dotCount > 1 or: [ digitCount = 0 ]) ifTrue: [
		KaleidoscopeSyntaxError
			signal: 'Malformed numeric literal: ' , lexeme
			at: aLocation ].
	^ KaleidoscopeToken
		  kind: #number
		  lexeme: lexeme
		  numberValue: (self parseFloatLexeme: lexeme at: aLocation)
		  location: aLocation
]

{ #category : 'private' }
KaleidoscopeLexer >> skipLineComment [

	| ch |
	[
		ch := self currentChar.
		ch notNil and: [ (self isNewlineChar: ch) not ] ]
		whileTrue: [ self advanceChar ]
]

{ #category : 'private' }
KaleidoscopeLexer >> skipWhitespaceAndComments [

	[
		[ self isWhitespaceChar: self currentChar ] whileTrue: [ self advanceChar ].
		self currentChar == $# ]
		whileTrue: [ self skipLineComment ]
]

{ #category : 'private' }
KaleidoscopeLexer >> tokenForIdentifier: anIdentifierString at: aLocation [

	| kind |
	kind := self class keywords
		        at: anIdentifierString
		        ifAbsent: [ #identifier ].
	^ KaleidoscopeToken
		  kind: kind
		  lexeme: anIdentifierString
		  location: aLocation
]

{ #category : 'lexing' }
KaleidoscopeLexer >> tokenizeAll [

	| tokens tok |
	tokens := OrderedCollection new.
	[
		tok := self nextToken.
		tokens add: tok.
		tok isEOF ] whileFalse.
	^ tokens asArray
]
