"
I represent a Chapter 7 mutable local variable binding expression (`var a = init1, b = init2 in body`) in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeVarInExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'bindings',
		'bodyExpr'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeVarInExprNode class >> bindings: aBindingsCollection body: aBodyNode at: aLocation [

	^ self new
		  bindings: aBindingsCollection asArray;
		  bodyExpr: aBodyNode;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeVarInExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitVarInExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeVarInExprNode >> astLabel [

	^ 'VarIn(' , (', ' join: (bindings collect: #key)) , ')'
]

{ #category : 'accessing' }
KaleidoscopeVarInExprNode >> bindings [

	^ bindings
]

{ #category : 'accessing' }
KaleidoscopeVarInExprNode >> bindings: anArray [

	bindings := anArray
]

{ #category : 'accessing' }
KaleidoscopeVarInExprNode >> bodyExpr [

	^ bodyExpr
]

{ #category : 'accessing' }
KaleidoscopeVarInExprNode >> bodyExpr: aNode [

	bodyExpr := aNode
]

{ #category : 'accessing' }
KaleidoscopeVarInExprNode >> children [

	| list |
	list := OrderedCollection new.
	bindings do: [ :assoc |
		assoc value ifNotNil: [ :initNode | list add: initNode ] ].
	list add: bodyExpr.
	^ list asArray
]
