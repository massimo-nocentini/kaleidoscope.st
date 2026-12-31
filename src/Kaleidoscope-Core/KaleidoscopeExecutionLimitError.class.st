"
I am signaled when a Kaleidoscope evaluation exceeds the session's `maxCallDepth` / `maxStackBytes` (`#callDepth`) or unified function-call + `for`-loop iteration step budget `maxLoopSteps` / `maxTileSteps` (`#loopBudget`) on either `#orc` or `#interpreter`.
"
Class {
	#name : 'KaleidoscopeExecutionLimitError',
	#superclass : 'KaleidoscopeError',
	#instVars : [
		'limitKind',
		'limit'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'signaling' }
KaleidoscopeExecutionLimitError class >> signalLimitKind: aKindSymbol limit: aLimitInteger [

	| msg |
	msg := aKindSymbol == #callDepth
		       ifTrue: [ 'Maximum call recursion depth exceeded (' , aLimitInteger asString , ')' ]
		       ifFalse: [
			       'Maximum execution step budget exceeded (calls and loop iterations: '
				       , aLimitInteger asString , ')' ].
	^ self new
		  limitKind: aKindSymbol;
		  limit: aLimitInteger;
		  messageText: msg;
		  signal
]

{ #category : 'signaling' }
KaleidoscopeExecutionLimitError class >> signalStackBytesLimit: aMaxStackBytesInteger [

	^ self new
		  limitKind: #callDepth;
		  limit: aMaxStackBytesInteger;
		  messageText:
			  'Maximum native call stack frame budget exceeded ('
				  , aMaxStackBytesInteger asString , ' bytes)';
		  signal
]

{ #category : 'accessing' }
KaleidoscopeExecutionLimitError >> limit [

	^ limit
]

{ #category : 'accessing' }
KaleidoscopeExecutionLimitError >> limit: anInteger [

	limit := anInteger
]

{ #category : 'accessing' }
KaleidoscopeExecutionLimitError >> limitKind [

	^ limitKind
]

{ #category : 'accessing' }
KaleidoscopeExecutionLimitError >> limitKind: aSymbol [

	limitKind := aSymbol
]
