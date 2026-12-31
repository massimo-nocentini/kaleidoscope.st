"
I represent a lexical token produced by `KaleidoscopeLexer`, carrying my token `kind`, raw `lexeme`, optional numeric value, and 1-based `KaleidoscopeSourceLocation`.
"
Class {
	#name : 'KaleidoscopeToken',
	#superclass : 'Object',
	#instVars : [
		'kind',
		'lexeme',
		'numberValue',
		'location'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeToken class >> kind: aKindSymbol lexeme: aLexemeString location: aLocation [

	^ self
		  kind: aKindSymbol
		  lexeme: aLexemeString
		  numberValue: nil
		  location: aLocation
]

{ #category : 'instance creation' }
KaleidoscopeToken class >> kind: aKindSymbol lexeme: aLexemeString numberValue: aFloatOrNil location: aLocation [

	^ self new
		  initializeKind: aKindSymbol
		  lexeme: aLexemeString
		  numberValue: aFloatOrNil
		  location: aLocation;
		  yourself
]

{ #category : 'initialization' }
KaleidoscopeToken >> initializeKind: aKindSymbol lexeme: aLexemeString numberValue: aFloatOrNil location: aLocation [

	kind := aKindSymbol.
	lexeme := aLexemeString.
	numberValue := aFloatOrNil.
	location := aLocation
]

{ #category : 'testing' }
KaleidoscopeToken >> isDelimiterOperator [

	^ kind == #operator and: [ #( '(' ')' ',' ';' ) includes: lexeme ]
]

{ #category : 'testing' }
KaleidoscopeToken >> isEOF [

	^ kind == #eof
]

{ #category : 'testing' }
KaleidoscopeToken >> isExactIntegerLiteral [

	^ kind == #number and: [ (lexeme includes: $.) not ]
]

{ #category : 'testing' }
KaleidoscopeToken >> isIdentifier [

	^ kind == #identifier
]

{ #category : 'testing' }
KaleidoscopeToken >> isKeyword [

	^ #( #def #extern #if #then #else #for #in #binary #unary #var ) includes: kind
]

{ #category : 'testing' }
KaleidoscopeToken >> isNumber [

	^ kind == #number
]

{ #category : 'testing' }
KaleidoscopeToken >> isOperator [

	^ kind == #operator
]

{ #category : 'testing' }
KaleidoscopeToken >> isOperator: aCharOrString [

	kind == #operator ifFalse: [ ^ false ].
	^ aCharOrString isCharacter
		  ifTrue: [ lexeme size = 1 and: [ lexeme first = aCharOrString ] ]
		  ifFalse: [ lexeme = aCharOrString ]
]

{ #category : 'accessing' }
KaleidoscopeToken >> kind [

	^ kind
]

{ #category : 'accessing' }
KaleidoscopeToken >> lexeme [

	^ lexeme
]

{ #category : 'accessing' }
KaleidoscopeToken >> location [

	^ location
]

{ #category : 'accessing' }
KaleidoscopeToken >> numberValue [

	^ numberValue
]

{ #category : 'printing' }
KaleidoscopeToken >> printOn: aStream [

	aStream
		nextPutAll: 'KaleidoscopeToken(';
		print: kind;
		nextPutAll: ', ';
		print: lexeme;
		nextPutAll: ' @ ';
		print: location;
		nextPut: $)
]
