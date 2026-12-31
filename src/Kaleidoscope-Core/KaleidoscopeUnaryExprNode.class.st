"
I represent a unary operator expression (`<op> operand`) in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeUnaryExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'operator',
		'operand'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeUnaryExprNode class >> operator: anOpString operand: anOperandNode at: aLocation [

	^ self new
		  operator: anOpString;
		  operand: anOperandNode;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeUnaryExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitUnaryExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeUnaryExprNode >> astLabel [

	^ 'Unary(' , operator , ')'
]

{ #category : 'accessing' }
KaleidoscopeUnaryExprNode >> children [

	^ { operand }
]

{ #category : 'accessing' }
KaleidoscopeUnaryExprNode >> operand [

	^ operand
]

{ #category : 'accessing' }
KaleidoscopeUnaryExprNode >> operand: aNode [

	operand := aNode
]

{ #category : 'accessing' }
KaleidoscopeUnaryExprNode >> operator [

	^ operator
]

{ #category : 'accessing' }
KaleidoscopeUnaryExprNode >> operator: anOpString [

	operator := anOpString
]
