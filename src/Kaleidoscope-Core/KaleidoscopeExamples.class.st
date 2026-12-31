"
I provide the 9 curated Chapter 1–9 Kaleidoscope tutorial examples and fractal rendering presets used by `KaleidoscopeWorkbenchPresenter` and headless tutorials, together with 10 headless-safe one-click `<example>` / `<sampleInstance>` methods:

- `KaleidoscopeExamples exampleChapter2And3Polynomials`
- `KaleidoscopeExamples exampleChapter4ExternMath`
- `KaleidoscopeExamples exampleChapter5RecursiveFibonacci`
- `KaleidoscopeExamples exampleChapter6AsciiMandelbrot`
- `KaleidoscopeExamples exampleChapter6NativeMandelbrot`
- `KaleidoscopeExamples exampleChapter6SeahorseValleyZoom`
- `KaleidoscopeExamples exampleChapter7MutableIterativeFibonacci`
- `KaleidoscopeExamples exampleChapter7JuliaSetFractal`
- `KaleidoscopeExamples exampleChapter8And9DwarfEvaluation`
- `KaleidoscopeExamples exampleChapter8And9RelocatableObjectWithDwarf`

Clicking the green play icon in Pharo's System Browser runs the example in a self-disposing `KaleidoscopeSession` and opens an Inspector on the result (the first 9 methods return a `KaleidoscopeEvalResult` with custom Spec2 `LLVM IR`, `Fractal Canvas`, `Kaleidoscope AST`, and `Eval Summary & Output` tabs, while `exampleChapter8And9RelocatableObjectWithDwarf` returns an `OrderedDictionary` `.o` & DWARF report); programmatic calls in headless Pharo 12–15 return the result object directly with zero UI popups.
"
Class {
	#name : 'KaleidoscopeExamples',
	#superclass : 'Object',
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'private' }
KaleidoscopeExamples class >> defaultFractalExtent [

	^ KaleidoscopeSession isOrcExecutionAvailable
		  ifTrue: [ 160 @ 120 ]
		  ifFalse: [ 24 @ 18 ]
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter2And3Polynomials [

	<example>
	<sampleInstance>
	^ self runPresetWithId: #ch2_polynomials
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter4ExternMath [

	<example>
	<sampleInstance>
	^ self runPresetWithId: #ch4_extern_bessel
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter5RecursiveFibonacci [

	<example>
	<sampleInstance>
	^ self runPresetWithId: #ch5_recursive_fib
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter6AsciiMandelbrot [

	<example>
	<sampleInstance>
	^ self runPresetWithId: #ch6_ascii_mandelbrot
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter6NativeMandelbrot [

	<example>
	<sampleInstance>
	^ self
		  runFractalPresetWithId: #ch6_native_mandelbrot
		  extent: self defaultFractalExtent
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter6SeahorseValleyZoom [

	<example>
	<sampleInstance>
	^ self
		  runFractalPresetWithId: #ch6_seahorse_zoom
		  extent: self defaultFractalExtent
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter7JuliaSetFractal [

	<example>
	<sampleInstance>
	^ self
		  runFractalPresetWithId: #ch7_julia_fractal
		  extent: self defaultFractalExtent
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter7MutableIterativeFibonacci [

	<example>
	<sampleInstance>
	^ self runPresetWithId: #ch7_mutable_fib
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter8And9DwarfEvaluation [

	<example>
	<sampleInstance>
	| preset session |
	preset := self presetWithId: #ch8_9_object_and_dwarf.
	session := KaleidoscopeSession new
		           optimizationLevel: 0;
		           debugInfo: true;
		           sourceFilename: 'ch8_9_example.ks';
		           yourself.
	^ [ session evaluate: (preset at: #source) ]
		  ensure: [ session dispose ]
]

{ #category : 'examples' }
KaleidoscopeExamples class >> exampleChapter8And9RelocatableObjectWithDwarf [

	<example>
	<sampleInstance>
	| preset compiler mod exportIR objError objBytes fmt hasDwarf sections exportedSyms |
	preset := self presetWithId: #ch8_9_object_and_dwarf.
	compiler := KaleidoscopeObjectCompiler new
		            source: (preset at: #source);
		            target: #host;
		            optimizationLevel: 2;
		            debugInfo: true;
		            sourceFilename: 'ch8_9_example.ks';
		            yourself.
	mod := compiler compileToModule.
	exportIR := mod printIR.
	objError := nil.
	objBytes := [ compiler compileModuleToObjectBytes: mod ]
		            on: KaleidoscopeTargetUnavailableError
		            do: [ :ex |
			            objError := ex messageText.
			            nil ].
	fmt := objBytes
		       ifNotNil: [ KaleidoscopeObjectCompiler detectObjectFormat: objBytes ]
		       ifNil: [
			       'Offline Target IR ('
			       , (objError ifNil: [ 'no binary backend' ]) , ')' ].
	hasDwarf := objBytes
		            ifNotNil: [
			            KaleidoscopeObjectCompiler objectHasDwarfDebugSections: objBytes ]
		            ifNil: [ compiler effectiveDebugInfo ].
	sections := objBytes
		            ifNotNil: [ KaleidoscopeObjectCompiler objectSectionNames: objBytes ]
		            ifNil: [ #(  ) ].
	exportedSyms := (mod functions collect: [ :f | f name ]) asArray.
	^ OrderedDictionary new
		  at: #targetTriple put: (mod targetTriple ifNil: [ '' ]);
		  at: #dataLayout put: (mod targetDataLayout ifNil: [ '' ]);
		  at: #irString put: exportIR;
		  at: #objectFormat put: fmt;
		  at: #objectBytes put: objBytes;
		  at: #objectSize put: (objBytes ifNotNil: [ objBytes size ] ifNil: [ 0 ]);
		  at: #hasDwarfDebugSections put: hasDwarf;
		  at: #sections put: sections;
		  at: #exportedSymbols put: exportedSyms;
		  yourself
]

{ #category : 'private' }
KaleidoscopeExamples class >> runFractalPresetWithId: anIdSymbol extent: aPoint [

	| preset session evalRes renderer fractalRes |
	preset := self presetWithId: anIdSymbol.
	session := KaleidoscopeSession new
		           optimizationLevel: 3;
		           yourself.
	^ [
		  evalRes := session evaluate: (preset at: #source).
		  renderer := KaleidoscopeMandelbrotRenderer new
			              session: session;
			              kernelFunctionName: (preset at: #kernel);
			              xMin: (preset at: #xMin);
			              xMax: (preset at: #xMax);
			              yMin: (preset at: #yMin);
			              yMax: (preset at: #yMax);
			              maxIterations: (preset at: #maxIterations);
			              palette: (preset at: #defaultPalette);
			              width: aPoint x;
			              height: aPoint y;
			              yourself.
		  fractalRes := renderer renderEvalResult.
		  fractalRes astNodes: evalRes astNodes.
		  fractalRes ]
		  ensure: [ session dispose ]
]

{ #category : 'private' }
KaleidoscopeExamples class >> runPresetWithId: anIdSymbol [

	| preset session |
	preset := self presetWithId: anIdSymbol.
	session := KaleidoscopeSession new
		           optimizationLevel: 2;
		           yourself.
	^ [ session evaluate: (preset at: #source) ]
		  ensure: [ session dispose ]
]

{ #category : 'presets' }
KaleidoscopeExamples class >> allPresets [

	^ {
		  self presetChapter2And3Polynomials.
		  self presetChapter4ExternMathAndBessel.
		  self presetChapter5RecursiveFibonacci.
		  self presetChapter6OperatorsAndAsciiMandelbrot.
		  self presetChapter6HighResMandelbrot.
		  self presetChapter6SeahorseValleyZoom.
		  self presetChapter7MutableIterativeFibonacci.
		  self presetChapter7JuliaSetFractal.
		  self presetChapter8And9ObjectAndDwarf }
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetWithId: anIdSymbol [

	^ self allPresets
		  detect: [ :p | (p at: #id) == anIdSymbol ]
		  ifNone: [ self allPresets first ]
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter2And3Polynomials [

	^ Dictionary new
		  at: #id put: #ch2_polynomials;
		  at: #title put: 'Ch. 2–3: Arithmetic & Polynomials';
		  at: #isFractal put: false;
		  at: #source put:
'# Chapters 2 & 3: Functions, Operator Precedence & SSA Arithmetic
def square(x) x * x;
def cube(x) x * square(x);
def horner_poly(x)
  ((2 * x - 5) * x + 3) * x + 7;

cube(3) + horner_poly(4)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter4ExternMathAndBessel [

	^ Dictionary new
		  at: #id put: #ch4_extern_bessel;
		  at: #title put: 'Ch. 4: extern sin/cos/atan2/fma & hypot';
		  at: #isFractal put: false;
		  at: #source put:
'# Chapter 4: Calling Native C99 <cmath> Functions (and POSIX libm on #orc)
extern sin(x);
extern cos(x);
extern atan2(y x);
extern hypot(x y);
extern fma(a b c);
extern printd(x);

def trig_identity(theta)
  fma(sin(theta), sin(theta), cos(theta) * cos(theta));

def polar_radius(x y)
  printd(hypot(x, y)) + hypot(x, y);

trig_identity(0.75) + atan2(1.0, 1.0) * 4.0 + polar_radius(3.0, 4.0)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter5RecursiveFibonacci [

	^ Dictionary new
		  at: #id put: #ch5_recursive_fib;
		  at: #title put: 'Ch. 5: Conditional & Recursive Fibonacci';
		  at: #isFractal put: false;
		  at: #source put:
'# Chapter 5: Control Flow (if/then/else, PHI nodes & for/in loops)
extern printd(x);

def fib(n)
  if n < 3 then
    1
  else
    fib(n - 1) + fib(n - 2);

(for k = 1, k < 8, 1 in printd(fib(k))) + fib(15)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter6HighResMandelbrot [

	^ Dictionary new
		  at: #id put: #ch6_native_mandelbrot;
		  at: #title put: 'Ch. 6: High-Res Native Mandelbrot Set';
		  at: #isFractal put: true;
		  at: #kernel put: 'mandelconverge';
		  at: #xMin put: -2.15;
		  at: #xMax put: 0.75;
		  at: #yMin put: -1.25;
		  at: #yMax put: 1.25;
		  at: #maxIterations put: 255;
		  at: #defaultPalette put: #classicTwilight;
		  at: #source put:
'# Chapter 6: High-Resolution Native -O3 Tiled Mandelbrot Kernel
def unary!(v) if v then 0 else 1;
def binary> 10 (LHS RHS) RHS < LHS;
def binary| 5 (LHS RHS) if LHS then 1 else if RHS then 1 else 0;

def mandelconverger(real imag iters creal cimag)
  if iters > 254 | (real * real + imag * imag > 4) then
    iters
  else
    mandelconverger(real * real - imag * imag + creal,
                    2 * real * imag + cimag,
                    iters + 1, creal, cimag);

def mandelconverge(real imag)
  mandelconverger(real, imag, 0, real, imag);

mandelconverge(-0.75, 0.1)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter6OperatorsAndAsciiMandelbrot [

	^ Dictionary new
		  at: #id put: #ch6_ascii_mandelbrot;
		  at: #title put: 'Ch. 6: User Operators & ASCII Mandelbrot';
		  at: #isFractal put: false;
		  at: #source put:
'# Chapter 6: User-Defined Unary/Binary Operators & ASCII Mandelbrot
extern putchard(char);

def unary!(v) if v then 0 else 1;
def binary> 10 (LHS RHS) RHS < LHS;
def binary| 5 (LHS RHS) if LHS then 1 else if RHS then 1 else 0;
def binary& 6 (LHS RHS) if !LHS then 0 else !!RHS;
def binary : 1 (x y) y;

def printdensity(d)
  if d > 8 then putchard(32)
  else if d > 4 then putchard(46)
  else if d > 2 then putchard(43)
  else putchard(42);

def mandelconverger(real imag iters creal cimag)
  if iters > 255 | (real * real + imag * imag > 4) then
    iters
  else
    mandelconverger(real * real - imag * imag + creal,
                    2 * real * imag + cimag,
                    iters + 1, creal, cimag);

def mandelconverge(real imag)
  mandelconverger(real, imag, 0, real, imag);

def mandelhelp(xmin xmax xstep ymin ymax ystep)
  for y = ymin, y < ymax, ystep in (
    (for x = xmin, x < xmax, xstep in
       printdensity(mandelconverge(x, y)))
    : putchard(10));

def mandel(realstart imagstart realmag imagmag)
  mandelhelp(realstart, realstart + realmag * 56, realmag,
             imagstart, imagstart + imagmag * 24, imagmag);

mandel(-2.2, -1.2, 0.055, 0.1)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter6SeahorseValleyZoom [

	^ Dictionary new
		  at: #id put: #ch6_seahorse_zoom;
		  at: #title put: 'Ch. 6: Seahorse Valley Deep Zoom';
		  at: #isFractal put: true;
		  at: #kernel put: 'mandelconverge';
		  at: #xMin put: -0.752;
		  at: #xMax put: -0.738;
		  at: #yMin put: 0.096;
		  at: #yMax put: 0.108;
		  at: #maxIterations put: 320;
		  at: #defaultPalette put: #inferno;
		  at: #source put:
'# Chapter 6: Seahorse Valley Zoom (-0.752..-0.738, 0.096..0.108)
def binary> 10 (LHS RHS) RHS < LHS;
def binary| 5 (LHS RHS) if LHS then 1 else if RHS then 1 else 0;

def mandelconverger(real imag iters creal cimag)
  if iters > 319 | (real * real + imag * imag > 4) then
    iters
  else
    mandelconverger(real * real - imag * imag + creal,
                    2 * real * imag + cimag,
                    iters + 1, creal, cimag);

def mandelconverge(real imag)
  mandelconverger(real, imag, 0, real, imag);

mandelconverge(-0.745, 0.102)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter7JuliaSetFractal [

	^ Dictionary new
		  at: #id put: #ch7_julia_fractal;
		  at: #title put: 'Ch. 7: Mutable var/in Julia Set Fractal';
		  at: #isFractal put: true;
		  at: #kernel put: 'juliaconverge';
		  at: #xMin put: -1.6;
		  at: #xMax put: 1.6;
		  at: #yMin put: -1.1;
		  at: #yMax put: 1.1;
		  at: #maxIterations put: 220;
		  at: #defaultPalette put: #ocean;
		  at: #source put:
'# Chapter 7: Mutable Local Variables (var/in) Iterative Julia Set
# Dynamical system z_{n+1} = z_n^2 + (-0.8 + 0.156i)
def binary : 1 (x y) y;
def binary> 10 (LHS RHS) RHS < LHS;

def juliaconverge(zx zy)
  var zr = zx, zi = zy, iters = 0, escaped = 0, nr = 0 in
  (for step = 0, step < 220, 1 in
     if escaped then 0 else
       (if (zr * zr + zi * zi) > 4 then
          escaped = 1
        else
          (nr = zr * zr - zi * zi - 0.8) :
          (zi = 2 * zr * zi + 0.156) :
          (zr = nr) :
          (iters = iters + 1))) :
  iters;

juliaconverge(0.1, 0.1)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter7MutableIterativeFibonacci [

	^ Dictionary new
		  at: #id put: #ch7_mutable_fib;
		  at: #title put: 'Ch. 7: Mutable var/in Iterative Fibonacci';
		  at: #isFractal put: false;
		  at: #source put:
'# Chapter 7: Mutable Variables (entry-block alloca & SSA mem2reg)
extern printd(x);
def binary : 1 (x y) y;

def fibi(x)
  if x < 3 then
    1
  else
    var a = 1, b = 1, c in
    (for i = 3, i < x, 1 in
       c = a + b :
       a = b :
       b = c) :
    b;

printd(fibi(10)) : printd(fibi(20)) : fibi(30)';
		  yourself
]

{ #category : 'presets' }
KaleidoscopeExamples class >> presetChapter8And9ObjectAndDwarf [

	^ Dictionary new
		  at: #id put: #ch8_9_object_and_dwarf;
		  at: #title put: 'Ch. 8–9: Object Code (.o) & DWARF Debug Info';
		  at: #isFractal put: false;
		  at: #source put:
'# Chapters 8 & 9: Standalone Relocatable Object (.o) Export & DWARF Debug Info
# Toggle "DWARF -g" and click "Compile .o" to inspect ELF64 / Mach-O / Wasm .o & DWARF!
def binary : 1 (x y) y;

def average(x y)
  (x + y) * 0.5;

def fibi(x)
  if x < 3 then
    1
  else
    var a = 1, b = 1, c in
    (for i = 3, i < x, 1 in
       c = a + b :
       a = b :
       b = c) :
    b;

average(3.0, 4.0) + fibi(10)';
		  yourself
]
