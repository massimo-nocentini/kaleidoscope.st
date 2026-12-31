"
I capture chronological `putchard` and `printd` output events from either `KaleidoscopeOrcJIT` or `KaleidoscopeInterpreter`, enforcing saturating `@llvm.fptosi.sat.i32.f64` byte conversion (`M8`), locale-independent `double` formatting, and bounded single-run truncation accounting (`M7`).
"
Class {
	#name : 'KaleidoscopeOutputBuffer',
	#superclass : 'Object',
	#instVars : [
		'capacity',
		'totalCount',
		'events'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'instance creation' }
KaleidoscopeOutputBuffer class >> capacity: anInteger [

	^ self new
		  initializeCapacity: anInteger;
		  yourself
]

{ #category : 'decoding' }
KaleidoscopeOutputBuffer class >> decodeFromTotalCount: totalInt capacity: capInt kindsBytes: kindsByteArray dataBytes: payloadByteArray [

	| buf stored |
	buf := self capacity: capInt.
	stored := (totalInt min: capInt) max: 0.
	1 to: stored do: [ :idx |
		| kind offset |
		kind := kindsByteArray at: idx.
		offset := (idx - 1) * 8 + 1.
		kind = 1
			ifTrue: [
				buf
					appendStoredCharByte:
					((payloadByteArray unsignedLongLongAt: offset) bitAnd: 16rFF) ]
			ifFalse: [
				kind = 2 ifTrue: [
					buf appendStoredDouble: (payloadByteArray doubleAt: offset) ] ] ].
	buf totalCount: (totalInt max: 0).
	^ buf
]

{ #category : 'formatting' }
KaleidoscopeOutputBuffer class >> formatPrintdDouble: aFloat [

	aFloat isNaN ifTrue: [ ^ 'nan' , String lf ].
	aFloat isInfinite ifTrue: [
		^ (aFloat > 0.0
			   ifTrue: [ 'inf' ]
			   ifFalse: [ '-inf' ]) , String lf ].
	^ aFloat printString , String lf
]

{ #category : 'formatting' }
KaleidoscopeOutputBuffer class >> maxNativeCapacity [

	^ 65536
]

{ #category : 'formatting' }
KaleidoscopeOutputBuffer class >> saturatingByteForDouble: aFloat [
	"Exact Smalltalk equivalent of `and i32 (call i32 @llvm.fptosi.sat.i32.f64(double %x)), 255`."

	| sat32 |
	aFloat isNaN ifTrue: [ ^ 0 ].
	aFloat >= 2147483647.0
		ifTrue: [ sat32 := 2147483647 ]
		ifFalse: [
			aFloat <= -2147483648.0
				ifTrue: [ sat32 := -2147483648 ]
				ifFalse: [ sat32 := aFloat truncated ] ].
	^ sat32 bitAnd: 16rFF
]

{ #category : 'private' }
KaleidoscopeOutputBuffer >> appendStoredCharByte: aByteInteger [

	events add: #char -> (aByteInteger bitAnd: 16rFF)
]

{ #category : 'private' }
KaleidoscopeOutputBuffer >> appendStoredDouble: aFloat [

	events add: #double -> aFloat
]

{ #category : 'accessing' }
KaleidoscopeOutputBuffer >> capacity [

	^ capacity
]

{ #category : 'initialization' }
KaleidoscopeOutputBuffer >> initializeCapacity: anInteger [

	capacity := ((anInteger ifNil: [ self class maxNativeCapacity ]) max: 0)
		            min: self class maxNativeCapacity.
	totalCount := 0.
	events := OrderedCollection new
]

{ #category : 'accessing' }
KaleidoscopeOutputBuffer >> outputString [

	| bytes |
	events isEmpty ifTrue: [ ^ '' ].
	bytes := ByteArray streamContents: [ :s |
		         events do: [ :assoc |
			         assoc key == #char
				         ifTrue: [ s nextPut: assoc value ]
				         ifFalse: [
					         (self class formatPrintdDouble: assoc value) asByteArray do: [ :b |
						         s nextPut: b ] ] ] ].
	^ String new: bytes size streamContents: [ :s |
		  1 to: bytes size do: [ :i | s nextPut: (Character value: (bytes at: i)) ] ]
]

{ #category : 'recording' }
KaleidoscopeOutputBuffer >> recordPrintd: aFloat [

	totalCount := totalCount + 1.
	events size < capacity ifTrue: [
		events add: #double -> aFloat asFloat ].
	^ 0.0
]

{ #category : 'recording' }
KaleidoscopeOutputBuffer >> recordPutchard: aFloat [

	totalCount := totalCount + 1.
	events size < capacity ifTrue: [
		events add: #char -> (self class saturatingByteForDouble: aFloat asFloat) ].
	^ 0.0
]

{ #category : 'accessing' }
KaleidoscopeOutputBuffer >> storedEventCount [

	^ events size
]

{ #category : 'accessing' }
KaleidoscopeOutputBuffer >> totalCount [

	^ totalCount
]

{ #category : 'accessing' }
KaleidoscopeOutputBuffer >> totalCount: anInteger [

	totalCount := anInteger
]

{ #category : 'accessing' }
KaleidoscopeOutputBuffer >> truncatedCount [

	^ (totalCount - capacity) max: 0
]
