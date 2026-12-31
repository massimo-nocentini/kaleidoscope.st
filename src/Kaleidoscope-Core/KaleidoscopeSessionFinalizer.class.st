"
I am a self-free `FinalizationRegistry` executor for `KaleidoscopeSession` (`M10`).
I hold only the session's `KaleidoscopeOrcJIT`, `customExternalSymbols` set, `Smalltalk session` `ValueHolder`, and `Mutex`—never a reference to `KaleidoscopeSession` itself—so unreachable sessions are garbage-collected normally while their registered custom external C symbols are deterministically removed from `LLVMOrcEngine`.
"
Class {
	#name : 'KaleidoscopeSessionFinalizer',
	#superclass : 'Object',
	#instVars : [
		'orcJIT',
		'customExternalSymbols',
		'sessionHolder',
		'mutex',
		'ownerToken'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeSessionFinalizer class >> orcJIT: anOrcJIT customExternalSymbols: aSet sessionHolder: aValueHolder mutex: aMutex [

	^ self
		  orcJIT: anOrcJIT
		  customExternalSymbols: aSet
		  sessionHolder: aValueHolder
		  mutex: aMutex
		  ownerToken: nil
]

{ #category : 'instance creation' }
KaleidoscopeSessionFinalizer class >> orcJIT: anOrcJIT customExternalSymbols: aSet sessionHolder: aValueHolder mutex: aMutex ownerToken: anOwnerToken [

	^ self new
		  initializeOrcJIT: anOrcJIT
		  customExternalSymbols: aSet
		  sessionHolder: aValueHolder
		  mutex: aMutex
		  ownerToken: anOwnerToken;
		  yourself
]

{ #category : 'finalization' }
KaleidoscopeSessionFinalizer >> finalize [

	mutex critical: [
		| eng syms |
		(sessionHolder notNil and: [
			 sessionHolder contents == Smalltalk session and: [
				 customExternalSymbols notNil and: [ customExternalSymbols isNotEmpty ] ] ])
			ifTrue: [
				eng := orcJIT ifNotNil: [ orcJIT engine ].
				syms := customExternalSymbols asArray.
				syms do: [ :sym |
					[
						KaleidoscopeSession
							unregisterOwnedExternalSymbol: sym
							ownerToken: ownerToken
							onEngine: eng ]
						on: Error
						do: [ :ignore | ] ] ].
		customExternalSymbols ifNotNil: [ customExternalSymbols removeAll ] ]
]

{ #category : 'initialization' }
KaleidoscopeSessionFinalizer >> initializeOrcJIT: anOrcJIT customExternalSymbols: aSet sessionHolder: aValueHolder mutex: aMutex ownerToken: anOwnerToken [

	orcJIT := anOrcJIT.
	customExternalSymbols := aSet.
	sessionHolder := aValueHolder.
	mutex := aMutex.
	ownerToken := anOwnerToken
]
