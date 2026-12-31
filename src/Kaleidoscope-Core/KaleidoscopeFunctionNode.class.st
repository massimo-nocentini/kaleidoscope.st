"
I represent a Kaleidoscope function definition (`prototype` + `body`), including anonymous top-level expressions (`__anon_expr`).
"
Class {
	#name : 'KaleidoscopeFunctionNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'prototype',
		'body',
		'isAnonymous'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeFunctionNode class >> anonymousBody: anExprNode at: aLocation [

	| proto |
	proto := KaleidoscopePrototypeNode
		         normalNamed: '__anon_expr'
		         argumentNames: #(  )
		         at: aLocation.
	^ self new
		  initializePrototype: proto
		  body: anExprNode
		  isAnonymous: true
		  at: aLocation;
		  yourself
]

{ #category : 'instance creation' }
KaleidoscopeFunctionNode class >> prototype: aPrototypeNode body: anExprNode at: aLocation [

	^ self new
		  initializePrototype: aPrototypeNode
		  body: anExprNode
		  isAnonymous: false
		  at: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeFunctionNode >> acceptVisitor: aVisitor [

	^ aVisitor visitFunctionNode: self
]

{ #category : 'displaying' }
KaleidoscopeFunctionNode >> astLabel [

	^ isAnonymous
		  ifTrue: [ 'TopLevelExpr(__anon_expr)' ]
		  ifFalse: [ 'Function(' , prototype name , '/' , prototype arity asString , ')' ]
]

{ #category : 'accessing' }
KaleidoscopeFunctionNode >> body [

	^ body
]

{ #category : 'accessing' }
KaleidoscopeFunctionNode >> children [

	^ {
		  prototype.
		  body }
]

{ #category : 'initialization' }
KaleidoscopeFunctionNode >> initializePrototype: aPrototypeNode body: anExprNode isAnonymous: aBoolean at: aLocation [

	prototype := aPrototypeNode.
	body := anExprNode.
	isAnonymous := aBoolean == true.
	location := aLocation
]

{ #category : 'testing' }
KaleidoscopeFunctionNode >> isAnonymous [

	^ isAnonymous == true
]

{ #category : 'testing' }
KaleidoscopeFunctionNode >> isFunctionNode [

	^ true
]

{ #category : 'accessing' }
KaleidoscopeFunctionNode >> name [

	^ prototype name
]

{ #category : 'accessing' }
KaleidoscopeFunctionNode >> prototype [

	^ prototype
]
