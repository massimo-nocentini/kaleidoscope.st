"
I represent a binary operator expression (`lhs <op> rhs`) in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeBinaryExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'operator',
		'lhs',
		'rhs'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeBinaryExprNode class >> operator: anOpString lhs: aLhsNode rhs: aRhsNode at: aLocation [

	^ self new
		  operator: anOpString;
		  lhs: aLhsNode;
		  rhs: aRhsNode;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeBinaryExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitBinaryExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeBinaryExprNode >> astLabel [

	^ 'Binary(' , operator , ')'
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> children [

	^ {
		  lhs.
		  rhs }
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> lhs [

	^ lhs
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> lhs: aNode [

	lhs := aNode
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> operator [

	^ operator
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> operator: anOpString [

	operator := anOpString
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> rhs [

	^ rhs
]

{ #category : 'accessing' }
KaleidoscopeBinaryExprNode >> rhs: aNode [

	rhs := aNode
]
