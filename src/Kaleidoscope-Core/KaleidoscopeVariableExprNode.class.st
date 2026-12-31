"
I represent a variable reference expression (`x`) in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeVariableExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'name'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeVariableExprNode class >> name: aNameString at: aLocation [

	^ self new
		  name: aNameString;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeVariableExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitVariableExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeVariableExprNode >> astLabel [

	^ 'Var(' , name , ')'
]

{ #category : 'testing' }
KaleidoscopeVariableExprNode >> isVariableExpr [

	^ true
]

{ #category : 'accessing' }
KaleidoscopeVariableExprNode >> name [

	^ name
]

{ #category : 'accessing' }
KaleidoscopeVariableExprNode >> name: aNameString [

	name := aNameString
]
