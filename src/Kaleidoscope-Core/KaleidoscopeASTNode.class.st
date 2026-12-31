"
I am the abstract root of all Kaleidoscope AST nodes, storing a 1-based `KaleidoscopeSourceLocation` and exposing `children`, `astLabel`, and `acceptVisitor:` for traversal, compilation, interpretation, and Spec2 AST inspection.
"
Class {
	#name : 'KaleidoscopeASTNode',
	#superclass : 'Object',
	#instVars : [
		'location'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'visiting' }
KaleidoscopeASTNode >> acceptVisitor: aVisitor [

	self subclassResponsibility
]

{ #category : 'displaying' }
KaleidoscopeASTNode >> astLabel [

	^ self class name
]

{ #category : 'accessing' }
KaleidoscopeASTNode >> children [

	^ #(  )
]

{ #category : 'testing' }
KaleidoscopeASTNode >> isFunctionNode [

	^ false
]

{ #category : 'testing' }
KaleidoscopeASTNode >> isNumberExpr [

	^ false
]

{ #category : 'testing' }
KaleidoscopeASTNode >> isPrototypeNode [

	^ false
]

{ #category : 'testing' }
KaleidoscopeASTNode >> isVariableExpr [

	^ false
]

{ #category : 'accessing' }
KaleidoscopeASTNode >> location [

	^ location
]

{ #category : 'accessing' }
KaleidoscopeASTNode >> location: aSourceLocationOrNil [

	location := aSourceLocationOrNil
]

{ #category : 'printing' }
KaleidoscopeASTNode >> printOn: aStream [

	aStream nextPutAll: self astLabel.
	location ifNotNil: [
		aStream
			nextPutAll: ' @ ';
			print: location ]
]
