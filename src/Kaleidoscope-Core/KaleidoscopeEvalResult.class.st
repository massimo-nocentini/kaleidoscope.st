"
I encapsulate the result of evaluating a Kaleidoscope script in `KaleidoscopeSession`, including its numeric `value` (or `nil` for pure definitions/externals), captured `output` string, `truncatedOutputCount`, clean and execution LLVM IR strings, parsed `astNodes`, `backendUsed` (`#orc` or `#interpreter`), `optimizationLevel`, and compilation/execution timings in microseconds.
"
Class {
	#name : 'KaleidoscopeEvalResult',
	#superclass : 'Object',
	#instVars : [
		'value',
		'allValues',
		'output',
		'storedOutputEventCount',
		'truncatedOutputCount',
		'irString',
		'executionIRString',
		'astNodes',
		'backendUsed',
		'optimizationLevel',
		'compileMicroseconds',
		'runMicroseconds',
		'renderedForm'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'accessing' }
KaleidoscopeEvalResult >> allValues [

	^ allValues ifNil: [
		  value ifNil: [ #(  ) ] ifNotNil: [ { value } ] ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> allValues: anArray [

	allValues := anArray
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> astNodes [

	^ astNodes ifNil: [ #(  ) ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> astNodes: anArray [

	astNodes := anArray
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> backendUsed [

	^ backendUsed
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> backendUsed: aSymbol [

	backendUsed := aSymbol
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> compileMicroseconds [

	^ compileMicroseconds ifNil: [ 0 ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> compileMicroseconds: anInteger [

	compileMicroseconds := anInteger
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> executionIRString [

	^ executionIRString ifNil: [ self irString ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> executionIRString: aString [

	executionIRString := aString
]

{ #category : 'testing' }
KaleidoscopeEvalResult >> hasValue [

	^ value notNil
]

{ #category : 'initialization' }
KaleidoscopeEvalResult >> initialize [

	super initialize.
	output := ''.
	truncatedOutputCount := 0.
	irString := ''.
	astNodes := #(  ).
	compileMicroseconds := 0.
	runMicroseconds := 0
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> irString [

	^ irString ifNil: [ '' ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> irString: aString [

	irString := aString
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> optimizationLevel [

	^ optimizationLevel ifNil: [ 2 ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> optimizationLevel: anInteger [

	optimizationLevel := anInteger
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> output [

	^ output ifNil: [ '' ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> output: aString [

	output := aString
]

{ #category : 'printing' }
KaleidoscopeEvalResult >> printOn: aStream [

	aStream
		nextPutAll: 'KaleidoscopeEvalResult(';
		nextPutAll: (value ifNil: [ '<definition>' ] ifNotNil: [ value printString ]);
		nextPutAll: ', backend=';
		print: backendUsed;
		nextPutAll: ', -O';
		print: self optimizationLevel;
		nextPut: $)
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> renderedForm [

	^ renderedForm
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> renderedForm: aFormOrNil [

	renderedForm := aFormOrNil
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> runMicroseconds [

	^ runMicroseconds ifNil: [ 0 ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> runMicroseconds: anInteger [

	runMicroseconds := anInteger
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> storedOutputEventCount [

	^ storedOutputEventCount ifNil: [ 0 ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> storedOutputEventCount: anInteger [

	storedOutputEventCount := anInteger
]

{ #category : 'printing' }
KaleidoscopeEvalResult >> summaryReportWithPalette: aPaletteSymbolOrNil [

	| fmtUs |
	fmtUs := [ :us |
		         | v |
		         v := us ifNil: [ 0 ].
		         v >= 1000
			         ifTrue: [ ((v / 1000.0) printShowingDecimalPlaces: 2) , ' ms' ]
			         ifFalse: [ v printString , ' us' ] ].
	^ String streamContents: [ :s |
		  s
			  nextPutAll: 'Backend: ';
			  nextPutAll: (backendUsed ifNil: [ '-' ]) asString;
			  nextPutAll: ' (-O';
			  print: self optimizationLevel;
			  nextPutAll: ')  |  Compile: ';
			  nextPutAll: (fmtUs value: self compileMicroseconds);
			  nextPutAll: '  |  Run: ';
			  nextPutAll: (fmtUs value: self runMicroseconds);
			  lf.
		  renderedForm
			  ifNotNil: [ :f |
				  s
					  nextPutAll: 'Rendered Fractal: ';
					  print: f width;
					  nextPut: $x;
					  print: f height;
					  nextPutAll: ' (32-bit ARGB'.
				  aPaletteSymbolOrNil ifNotNil: [ :pal |
					  s
						  nextPutAll: ', palette=';
						  nextPutAll: pal asString ].
				  s
					  nextPut: $);
					  lf ]
			  ifNil: [
				  s
					  nextPutAll: 'Result: ';
					  nextPutAll: (value
							   ifNil: [ '<definition / extern>' ]
							   ifNotNil: [ :v | v printString ]);
					  lf ].
		  self output isNotEmpty ifTrue: [
			  s
				  nextPutAll: '--- Captured Output ---';
				  lf;
				  nextPutAll: self output.
			  (self output endsWith: String lf) ifFalse: [ s lf ] ].
		  self truncatedOutputCount > 0 ifTrue: [
			  s
				  nextPutAll: '[truncated ';
				  print: self truncatedOutputCount;
				  nextPutAll: ' output events]';
				  lf ] ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> truncatedOutputCount [

	^ truncatedOutputCount ifNil: [ 0 ]
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> truncatedOutputCount: anInteger [

	truncatedOutputCount := anInteger
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> value [

	^ value
]

{ #category : 'accessing' }
KaleidoscopeEvalResult >> value: aFloatOrNil [

	value := aFloatOrNil
]
