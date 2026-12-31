"
I represent a Kaleidoscope function prototype (`#normal`, `#unary`, or `#binary`), capturing its signature name, parameter list, optional operator character, and binary precedence (`1..100`).
"
Class {
	#name : 'KaleidoscopePrototypeNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'kind',
		'name',
		'argumentNames',
		'operatorChar',
		'precedence'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopePrototypeNode class >> binaryOperator: anOpString precedence: aPrecInteger argumentNames: anArgNamesArray at: aLocation [

	^ self new
		  initializeKind: #binary
		  name: 'binary' , anOpString
		  argumentNames: anArgNamesArray asArray
		  operatorChar: anOpString
		  precedence: aPrecInteger
		  at: aLocation;
		  yourself
]

{ #category : 'instance creation' }
KaleidoscopePrototypeNode class >> normalNamed: aNameString argumentNames: anArgNamesArray at: aLocation [

	^ self new
		  initializeKind: #normal
		  name: aNameString
		  argumentNames: anArgNamesArray asArray
		  operatorChar: nil
		  precedence: nil
		  at: aLocation;
		  yourself
]

{ #category : 'instance creation' }
KaleidoscopePrototypeNode class >> unaryOperator: anOpString argumentNames: anArgNamesArray at: aLocation [

	^ self new
		  initializeKind: #unary
		  name: 'unary' , anOpString
		  argumentNames: anArgNamesArray asArray
		  operatorChar: anOpString
		  precedence: nil
		  at: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopePrototypeNode >> acceptVisitor: aVisitor [

	^ aVisitor visitPrototypeNode: self
]

{ #category : 'accessing' }
KaleidoscopePrototypeNode >> argumentNames [

	^ argumentNames
]

{ #category : 'accessing' }
KaleidoscopePrototypeNode >> arity [

	^ argumentNames size
]

{ #category : 'displaying' }
KaleidoscopePrototypeNode >> astLabel [

	^ precedence
		  ifNil: [ 'Prototype(' , name , '(' , (' ' join: argumentNames) , '))' ]
		  ifNotNil: [
			  'Prototype(' , name , ' [prec=' , precedence asString , '] ('
			  , (' ' join: argumentNames) , '))' ]
]

{ #category : 'initialization' }
KaleidoscopePrototypeNode >> initializeKind: aKindSymbol name: aNameString argumentNames: anArgNamesArray operatorChar: anOpStringOrNil precedence: aPrecIntOrNil at: aLocation [

	kind := aKindSymbol.
	name := aNameString.
	argumentNames := anArgNamesArray.
	operatorChar := anOpStringOrNil.
	precedence := aPrecIntOrNil.
	location := aLocation
]

{ #category : 'testing' }
KaleidoscopePrototypeNode >> isBinaryOp [

	^ kind == #binary
]

{ #category : 'testing' }
KaleidoscopePrototypeNode >> isNormal [

	^ kind == #normal
]

{ #category : 'testing' }
KaleidoscopePrototypeNode >> isOperator [

	^ kind == #unary or: [ kind == #binary ]
]

{ #category : 'testing' }
KaleidoscopePrototypeNode >> isPrototypeNode [

	^ true
]

{ #category : 'testing' }
KaleidoscopePrototypeNode >> isUnaryOp [

	^ kind == #unary
]

{ #category : 'accessing' }
KaleidoscopePrototypeNode >> kind [

	^ kind
]

{ #category : 'accessing' }
KaleidoscopePrototypeNode >> name [

	^ name
]

{ #category : 'accessing' }
KaleidoscopePrototypeNode >> operatorChar [

	^ operatorChar
]

{ #category : 'accessing' }
KaleidoscopePrototypeNode >> precedence [

	^ precedence
]
