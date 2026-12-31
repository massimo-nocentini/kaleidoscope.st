"
I represent a function call expression (`callee(arg1, ..., argN)`) in Kaleidoscope.
"
Class {
	#name : 'KaleidoscopeCallExprNode',
	#superclass : 'KaleidoscopeASTNode',
	#instVars : [
		'callee',
		'arguments'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeCallExprNode class >> callee: aNameString arguments: anArgumentsArray at: aLocation [

	^ self new
		  callee: aNameString;
		  arguments: anArgumentsArray asArray;
		  location: aLocation;
		  yourself
]

{ #category : 'visiting' }
KaleidoscopeCallExprNode >> acceptVisitor: aVisitor [

	^ aVisitor visitCallExprNode: self
]

{ #category : 'accessing' }
KaleidoscopeCallExprNode >> arguments [

	^ arguments
]

{ #category : 'accessing' }
KaleidoscopeCallExprNode >> arguments: anArray [

	arguments := anArray
]

{ #category : 'displaying' }
KaleidoscopeCallExprNode >> astLabel [

	^ 'Call(' , callee , '/' , arguments size asString , ')'
]

{ #category : 'accessing' }
KaleidoscopeCallExprNode >> callee [

	^ callee
]

{ #category : 'accessing' }
KaleidoscopeCallExprNode >> callee: aNameString [

	callee := aNameString
]

{ #category : 'accessing' }
KaleidoscopeCallExprNode >> children [

	^ arguments
]
