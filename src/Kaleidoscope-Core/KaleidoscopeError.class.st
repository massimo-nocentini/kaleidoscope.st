"
I am the abstract root exception for Kaleidoscope lexical, syntactic, semantic/codegen, and execution-limit errors, carrying an optional 1-based `KaleidoscopeSourceLocation`.
"
Class {
	#name : 'KaleidoscopeError',
	#superclass : 'Error',
	#instVars : [
		'location'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'signaling' }
KaleidoscopeError class >> signal: aMessageString at: aLocationOrNil [

	| fullMessage |
	fullMessage := aLocationOrNil
		               ifNil: [ aMessageString ]
		               ifNotNil: [ aMessageString , ' (at ' , aLocationOrNil printString , ')' ].
	^ self new
		  location: aLocationOrNil;
		  messageText: fullMessage;
		  signal
]

{ #category : 'accessing' }
KaleidoscopeError >> location [

	^ location
]

{ #category : 'accessing' }
KaleidoscopeError >> location: aSourceLocationOrNil [

	location := aSourceLocationOrNil
]
