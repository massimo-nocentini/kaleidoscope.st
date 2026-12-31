"
I load `kaleidoscope.st`, a clean-room Pharo Smalltalk implementation of the official LLVM Kaleidoscope language tutorial (Chapters 1–7) and interactive Spec2 Mandelbrot Workbench powered by `llvm.st` and `pharo-vm`'s embedded LLVM 23 ORC JIT (`LLVMOrcPlugin`), with an IEEE-754-safe pure-Smalltalk interpreter fallback for stock Pharo 12–15 and WebAssembly VMs:

- `Kaleidoscope-Core`: lexer with 1-based `line:column` source locations, AST hierarchy, operator-precedence parser with user-defined unary/binary operators, SSA + entry-block `alloca` LLVM IR code generator (`kal.fn.*` mangled symbols, `!llvmir.orc.extern_c` C interop, recursion & loop-step guards), live ORC JIT session (`KaleidoscopeSession`, `KaleidoscopeOrcJIT`), IEEE-754-safe `KaleidoscopeInterpreter`, and row-tiled fractal renderer (`KaleidoscopeMandelbrotRenderer`);
- `Kaleidoscope-Spec`: `KaleidoscopeWorkbenchPresenter` (curated Chapter 1–7 preset gallery, live `LLVMIRTextStyler` LLVM IR pane, `Form` fractal canvas, AST tree inspector, session symbol table) and Spec2 Inspector extensions;
- `Kaleidoscope-Tests` and `Kaleidoscope-Spec-Tests`: differential `#orc` vs `#interpreter` parity and UI verification suites.
"
Class {
	#name : 'BaselineOfKaleidoscope',
	#superclass : 'BaselineOf',
	#category : 'BaselineOfKaleidoscope',
	#package : 'BaselineOfKaleidoscope'
}

{ #category : 'baselines' }
BaselineOfKaleidoscope >> baseline: spec [

	<baseline>
	spec for: #common do: [
		spec
			baseline: 'LLVM'
			with: [
				spec
					repository: 'github://massimo-nocentini/llvm.st:master/src';
					loads: #( 'Core' ) ];
			project: 'LLVMSpec'
			copyFrom: 'LLVM'
			with: [ spec loads: #( 'Spec' ) ].
		spec
			package: 'Kaleidoscope-Core'
			with: [ spec requires: #( 'LLVM' ) ];
			package: 'Kaleidoscope-Spec'
			with: [ spec requires: #( 'Kaleidoscope-Core' 'LLVMSpec' ) ];
			package: 'Kaleidoscope-Tests'
			with: [ spec requires: #( 'Kaleidoscope-Core' ) ];
			package: 'Kaleidoscope-Spec-Tests'
			with: [ spec requires: #( 'Kaleidoscope-Spec' 'Kaleidoscope-Tests' ) ].
		spec
			group: 'Core' with: #( 'Kaleidoscope-Core' );
			group: 'Tests' with: #( 'Kaleidoscope-Tests' );
			group: 'headless' with: #( 'Core' 'Tests' );
			group: 'UI' with: #( 'Core' 'Kaleidoscope-Spec' );
			group: 'UITests' with: #( 'Kaleidoscope-Spec-Tests' );
			group: 'default' with: #( 'UI' 'Tests' 'UITests' ) ]
]
