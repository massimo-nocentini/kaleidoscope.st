"
I represent an IEEE-754 double-precision numeric literal expression in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeNumberExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'value'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeNumberExprNode class >> value: aFloat at: aLocation [

	^ self new
		  value: aFloat asFloat;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeNumberExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitNumberExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeNumberExprNode >> astLabel [

	^ 'Number(' , value printString , ')'
]

{ #category : 'testing' }
KaleidoscopeNumberExprNode >> isNumberExpr [

	^ true
]

{ #category : 'accessing' }
KaleidoscopeNumberExprNode >> value [

	^ value
]

{ #category : 'accessing' }
KaleidoscopeNumberExprNode >> value: aFloat [

	value := aFloat
]
