"
I represent a 1-based `(line, column)` source position in Kaleidoscope source code.
"
Class {
	#name : 'KaleidoscopeSourceLocation',
	#superclass : 'Object',
	#instVars : [
		'line',
		'column',
		'offset'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeSourceLocation class >> line: lineInteger column: columnInteger [

	^ self
		  line: lineInteger
		  column: columnInteger
		  offset: nil
]

{ #category : 'instance creation' }
KaleidoscopeSourceLocation class >> line: lineInteger column: columnInteger offset: offsetIntegerOrNil [

	^ self new
		  initializeLine: lineInteger
		  column: columnInteger
		  offset: offsetIntegerOrNil;
		  yourself
]

{ #category : 'comparing' }
KaleidoscopeSourceLocation >> = anObject [

	self == anObject ifTrue: [ ^ true ].
	self class == anObject class ifFalse: [ ^ false ].
	^ line = anObject line and: [ column = anObject column ]
]

{ #category : 'accessing' }
KaleidoscopeSourceLocation >> column [

	^ column
]

{ #category : 'comparing' }
KaleidoscopeSourceLocation >> hash [

	^ (line hash bitMultiply: 31) bitXor: column hash
]

{ #category : 'initialization' }
KaleidoscopeSourceLocation >> initializeLine: lineInteger column: columnInteger offset: offsetIntegerOrNil [

	line := lineInteger.
	column := columnInteger.
	offset := offsetIntegerOrNil
]

{ #category : 'accessing' }
KaleidoscopeSourceLocation >> line [

	^ line
]

{ #category : 'accessing' }
KaleidoscopeSourceLocation >> offset [

	^ offset
]

{ #category : 'printing' }
KaleidoscopeSourceLocation >> printOn: aStream [

	aStream
		print: line;
		nextPut: $:;
		print: column
]
