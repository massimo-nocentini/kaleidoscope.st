"
I represent a conditional expression (`if cond then thenExpr else elseExpr`) in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeIfExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'conditionExpr',
		'thenExpr',
		'elseExpr'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeIfExprNode class >> condition: aCondNode then: aThenNode else: anElseNode at: aLocation [

	^ self new
		  conditionExpr: aCondNode;
		  thenExpr: aThenNode;
		  elseExpr: anElseNode;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeIfExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitIfExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeIfExprNode >> astLabel [

	^ 'IfThenElse'
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> children [

	^ {
		  conditionExpr.
		  thenExpr.
		  elseExpr }
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> conditionExpr [

	^ conditionExpr
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> conditionExpr: aNode [

	conditionExpr := aNode
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> elseExpr [

	^ elseExpr
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> elseExpr: aNode [

	elseExpr := aNode
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> thenExpr [

	^ thenExpr
]

{ #category : 'accessing' }
KaleidoscopeIfExprNode >> thenExpr: aNode [

	thenExpr := aNode
]
