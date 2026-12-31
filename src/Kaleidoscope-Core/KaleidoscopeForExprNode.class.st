"
I represent a `for var = start, end [, step] in body` loop expression in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeForExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'variableName',
		'startExpr',
		'endExpr',
		'stepExpr',
		'bodyExpr'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeForExprNode class >> variableName: aNameString start: aStartNode end: anEndNode step: aStepNodeOrNil body: aBodyNode at: aLocation [

	^ self new
		  variableName: aNameString;
		  startExpr: aStartNode;
		  endExpr: anEndNode;
		  stepExpr: aStepNodeOrNil;
		  bodyExpr: aBodyNode;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeForExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitForExprNode: self
]

{ #category : 'displaying' }
KaleidoscopeForExprNode >> astLabel [

	^ 'For(' , variableName , ')'
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> bodyExpr [

	^ bodyExpr
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> bodyExpr: aNode [

	bodyExpr := aNode
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> children [

	^ stepExpr
		  ifNil: [
			  {
				  startExpr.
				  endExpr.
				  bodyExpr } ]
		  ifNotNil: [
			  {
				  startExpr.
				  endExpr.
				  stepExpr.
				  bodyExpr } ]
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> endExpr [

	^ endExpr
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> endExpr: aNode [

	endExpr := aNode
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> startExpr [

	^ startExpr
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> startExpr: aNode [

	startExpr := aNode
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> stepExpr [

	^ stepExpr
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> stepExpr: aNodeOrNil [

	stepExpr := aNodeOrNil
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> variableName [

	^ variableName
]

{ #category : 'accessing' }
KaleidoscopeForExprNode >> variableName: aNameString [

	variableName := aNameString
]
