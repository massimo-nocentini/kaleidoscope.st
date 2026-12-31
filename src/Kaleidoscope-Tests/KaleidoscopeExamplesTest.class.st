Class {
	#name : 'KaleidoscopeExamplesTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'tests' }
KaleidoscopeExamplesTest >> testAllCoreExamplePragmasExecuteCleanlyAndDisposeTemporarySessions [

	| expectedSelectors examplePragmas samplePragmas expectedExtent nonSlotUnitCount beforeUnits r1 r2 r3 r4 r5 r6 r7 r8 r9 r10 fmt |
	expectedSelectors := #(
		#exampleChapter2And3Polynomials
		#exampleChapter4ExternMath
		#exampleChapter5RecursiveFibonacci
		#exampleChapter6AsciiMandelbrot
		#exampleChapter6NativeMandelbrot
		#exampleChapter6SeahorseValleyZoom
		#exampleChapter7JuliaSetFractal
		#exampleChapter7MutableIterativeFibonacci
		#exampleChapter8And9DwarfEvaluation
		#exampleChapter8And9RelocatableObjectWithDwarf ).

	examplePragmas := Pragma allNamed: #example in: KaleidoscopeExamples class.
	samplePragmas := Pragma allNamed: #sampleInstance in: KaleidoscopeExamples class.
	self assert: examplePragmas size equals: 10.
	self assert: samplePragmas size equals: 10.
	self
		assert: (examplePragmas collect: [ :p | p method selector ]) sorted asArray
		equals: expectedSelectors.
	self
		assert: (samplePragmas collect: [ :p | p method selector ]) sorted asArray
		equals: expectedSelectors.

	nonSlotUnitCount := [
		                    | stats |
		                    stats := LLVMOrcEngine default registryStats.
		                    (stats at: #activeUnits) - (stats at: #liveCount) ].
	beforeUnits := 0.
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		LLVMOrcEngine default isEnabled ifFalse: [ LLVMOrcEngine default enable ].
		LLVMOrcEngine default reclaim.
		beforeUnits := nonSlotUnitCount value ].

	r1 := KaleidoscopeExamples exampleChapter2And3Polynomials.
	self assert: r1 value equals: 94.0.
	self assert: (r1 irString includesSubstring: '@kal.fn.horner_poly').

	r2 := KaleidoscopeExamples exampleChapter4ExternMath.
	self assert: (r2 value - (6.0 + Float pi)) abs < 1.0e-12.
	self assert: (r2 output includesSubstring: '5').
	self assert: (r2 irString includesSubstring: 'declare double @fma(').

	r3 := KaleidoscopeExamples exampleChapter5RecursiveFibonacci.
	self assert: r3 value equals: 610.0.
	self assert: r3 output isNotEmpty.
	self assert: (r3 output includesSubstring: '13').

	r4 := KaleidoscopeExamples exampleChapter6AsciiMandelbrot.
	self assert: (r4 output includesSubstring: '*').
	self assert: (r4 output includesSubstring: '+').

	expectedExtent := KaleidoscopeSession isOrcExecutionAvailable
		                  ifTrue: [ 160 @ 120 ]
		                  ifFalse: [ 24 @ 18 ].
	self assert: KaleidoscopeExamples defaultFractalExtent equals: expectedExtent.

	r5 := KaleidoscopeExamples exampleChapter6NativeMandelbrot.
	self assert: r5 renderedForm notNil.
	self assert: r5 renderedForm extent equals: expectedExtent.
	self assert: r5 renderedForm depth equals: 32.
	self assert: r5 renderedForm bits asSet size > 4.
	self assert: r5 astNodes isNotEmpty.

	r6 := KaleidoscopeExamples exampleChapter6SeahorseValleyZoom.
	self assert: r6 renderedForm notNil.
	self assert: r6 renderedForm extent equals: expectedExtent.
	self assert: r6 renderedForm depth equals: 32.
	self assert: r6 renderedForm bits asSet size > 4.
	self assert: r6 astNodes isNotEmpty.

	r7 := KaleidoscopeExamples exampleChapter7MutableIterativeFibonacci.
	self assert: r7 value equals: 832040.0.
	self assert: (r7 output includesSubstring: '6765').

	r8 := KaleidoscopeExamples exampleChapter7JuliaSetFractal.
	self assert: r8 renderedForm notNil.
	self assert: r8 renderedForm extent equals: expectedExtent.
	self assert: r8 renderedForm depth equals: 32.
	self assert: r8 renderedForm bits asSet size > 4.
	self assert: r8 astNodes isNotEmpty.

	r9 := KaleidoscopeExamples exampleChapter8And9DwarfEvaluation.
	self assert: r9 value equals: 58.5.
	self assert: (r9 irString includesSubstring: '!llvm.dbg.cu').
	self assert: (r9 irString includesSubstring: 'distinct !DISubprogram(').
	self assert: (r9 irString includesSubstring: 'ch8_9_example.ks').

	r10 := KaleidoscopeExamples exampleChapter8And9RelocatableObjectWithDwarf.
	#( #targetTriple #dataLayout #irString #objectFormat #objectBytes
	   #objectSize #hasDwarfDebugSections #sections #exportedSymbols ) do: [ :key |
		self assert: (r10 includesKey: key) description: 'Missing key ' , key printString ].
	self assert: (r10 at: #targetTriple) isNotEmpty.
	self assert: (r10 at: #dataLayout) isNotEmpty.
	self assert: ((r10 at: #irString) includesSubstring: '!llvm.dbg.cu').
	self assert: ((r10 at: #irString) includesSubstring: 'define double @average(').
	self assert: ((r10 at: #exportedSymbols) includes: 'average').
	self assert: ((r10 at: #exportedSymbols) includes: 'fibi').
	self assert: (r10 at: #hasDwarfDebugSections).
	fmt := r10 at: #objectFormat.
	self assert: ((#( 'ELF64' 'Mach-O 64' 'Wasm Object' ) includes: fmt) or: [
			 fmt beginsWith: 'Offline Target IR' ]).
	(r10 at: #objectBytes)
		ifNotNil: [ :bytes |
			self assert: (r10 at: #objectSize) equals: bytes size.
			self assert: bytes size > 64.
			self assert: (r10 at: #sections) isNotEmpty ]
		ifNil: [
			self assert: (r10 at: #objectSize) equals: 0.
			self assert: (r10 at: #sections) isEmpty ].

	KaleidoscopeSession isOrcExecutionAvailable ifFalse: [
		| prevLlc offlineReport |
		prevLlc := [ OSEnvironment current at: 'LLC_BINARY' ifAbsent: [ nil ] ]
			           on: Error
			           do: [ nil ].
		[
			[ OSEnvironment current at: 'LLC_BINARY' put: '/nonexistent_kal_example_llc' ]
				on: Error
				do: [ :ignore | ].
			offlineReport := KaleidoscopeExamples exampleChapter8And9RelocatableObjectWithDwarf.
			self assert: ((offlineReport at: #objectFormat) beginsWith: 'Offline Target IR').
			self assert: (offlineReport at: #objectBytes) isNil.
			self assert: (offlineReport at: #objectSize) equals: 0.
			self assert: (offlineReport at: #hasDwarfDebugSections) ]
			ensure: [
				[
					prevLlc
						ifNil: [ OSEnvironment current removeKey: 'LLC_BINARY' ]
						ifNotNil: [ :v | OSEnvironment current at: 'LLC_BINARY' put: v ] ]
					on: Error
					do: [ :ignore | ] ] ].

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		LLVMOrcEngine default reclaim.
		self assert: nonSlotUnitCount value equals: beforeUnits.
		self assert: (LLVMOrcEngine default registryStats at: #retiredPendingUnits) equals: 0.
		self assert: (LLVMOrcEngine default activeUnits noneSatisfy: [ :u |
				 (u name ifNil: [ '' ]) beginsWith: 'kaleidoscope' ]) ]
]
