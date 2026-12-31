# `kaleidoscope.st` — LLVM Kaleidoscope Tutorial (Chapters 1–9) & Live Mandelbrot Workbench in Pharo Smalltalk

`kaleidoscope.st` is a clean-room Pharo Smalltalk implementation of the complete [LLVM Kaleidoscope Language Tutorial ("My First Language Frontend with LLVM", Chapters 1–9)](https://llvm.org/docs/tutorial/MyFirstLanguageFrontend/index.html) powered by [`llvm.st`](https://github.com/massimo-nocentini/llvm.st) and `pharo-vm`'s embedded LLVM 23 ORC JIT (`LLVMOrcPlugin`), paired with an IEEE-754-safe pure-Smalltalk interpreter fallback for stock Pharo 12–15 and WebAssembly VMs.

![Kaleidoscope LLVM Workbench — Ch. 6 Native -O3 ORC Tiled Mandelbrot Set & Captured putchard ASCII Art with Styled LLVM IR](docs/images/kaleidoscope-workbench-light.png)

![Kaleidoscope LLVM Workbench — Ch. 8–9 DWARF -g Debug Metadata & In-Process ELF64 .o Section Inspector](docs/images/kaleidoscope-workbench-ch89-dwarf-light.png)

![Kaleidoscope LLVM Workbench — Dark Theme Seahorse Valley (#inferno) & Ch. 7 Mutable var/in Julia Set (#ocean)](docs/images/kaleidoscope-workbench-dark.png)

---

## Highlights

- **Complete Chapters 1–9 Language, Object-Compiler & DWARF Pipeline**:
  - **Ch. 1 (`KaleidoscopeLexer`)**: `#` comments, 10 keywords (`def`, `extern`, `if`, `then`, `else`, `for`, `in`, `binary`, `unary`, `var`), identifiers (`[A-Za-z][A-Za-z0-9_]*`), strict IEEE-754 numeric literals, single-character ASCII operators, and 1-based `line:column` source spans on every token, AST node, and exception.
  - **Ch. 2 (`KaleidoscopeASTNode` & `KaleidoscopeParser`)**: recursive descent + left-associative operator-precedence climbing with live `binaryPrecedence` updates and atomic error rollback.
  - **Ch. 3 (`KaleidoscopeCodegen`)**: canonical LLVM IR emission via `LLVMModule`, `LLVMFunction`, `LLVMIRBuilder`, `LLVMType double`, and exact 64-bit IEEE-754 hex constants (`LLVMValue f64:`). All user definitions emit under `@kal.fn.*` so LLVM `TargetLibraryInfo` never hijacks user functions named `exp` or `memset`.
  - **Ch. 4 (`KaleidoscopeSession`, `KaleidoscopeOrcJIT`, `KaleidoscopeInterpreter`)**: live `-O0..-O3` compilation and zero-flush ABI v3 primitive invocation via `LLVMOrcEngine`, arbitrary C99/POSIX `<cmath>` & `dlopen` shared-library interop (`!llvmir.orc.extern_c`), custom C function pointer registration, saturating `putchard` / `printd` output capture, and differential parity against `KaleidoscopeInterpreter`.
  - **Ch. 5**: `if/then/else` with nested-branch `phi` predecessor tracking and `for var = start, cond [, step] in body` loops matching upstream `toy.cpp` evaluation order, guarded by `maxCallDepth`, native C stack-frame `maxStackBytes`, and a unified `maxLoopSteps` execution-step budget counting both function calls and loop iterations.
  - **Ch. 6**: user-defined `unary` and `binary` operators (`!`, `:`, `>`, `|`, `&`, custom precedences `1..100`, default `30`) plus ASCII and row-tiled native `-O3` Mandelbrot rendering (`KaleidoscopeMandelbrotRenderer`).
  - **Ch. 7**: mutable parameters and local `var a = init1, b = init2 in body` bindings lowered via entry-block `alloca double, align 8` slots for LLVM `mem2reg` SSA promotion.
  - **Ch. 8 (`KaleidoscopeObjectCompiler`)**: standalone relocatable object file (`.o`) compilation with unmangled exported C ABI linkage (`define double @average(...) nounwind "no-builtins"`), deterministic C-safe operator mangling (`__kal_unary_<hex>`, `__kal_binary_<hex>`), in-process host `.o` emission via `LLVMOrcPlugin >> primitiveCompileObject`, offline multi-target `target triple` + `target datalayout` generation (`#host`, `#x86_64`, `#aarch64`, `#'arm64-apple-darwin'`, `#wasm64`), and automatic `llc -filetype=obj` cross-compilation fallback for linking directly with C/C++ drivers (`cc driver.c average.o`).
  - **Ch. 9 (DWARF Debug Information)**: reusable DWARF v4 metadata builders in `llvm.st` (`!DICompileUnit`, `!DIFile`, `!DIBasicType`, `!DISubroutineType`, `distinct !DISubprogram`, `!DILocalVariable`, `!DILocation`, `@llvm.dbg.declare`) integrated across `KaleidoscopeCodegen`, `KaleidoscopeSession` (`debugInfo: true`), and `KaleidoscopeObjectCompiler` (emitting real `.debug_info` / `.debug_line` sections inspectable with `gdb`, `lldb`, and `llvm-dwarfdump`).
- **Interactive Spec2 Workbench (`Kaleidoscope-Spec`)**:
  - Open `KaleidoscopeWorkbenchPresenter open` (or **World Menu > Tools > Kaleidoscope LLVM Workbench**) to explore 9 curated Chapter 1–9 presets across a responsive two-row toolbar, toggle live `DWARF -g` metadata, inspect `LLVMIRTextStyler`-highlighted LLVM IR, render high-resolution Mandelbrot, Seahorse Valley, and Julia Set fractals across 4 color palettes (`#classicTwilight`, `#inferno`, `#ocean`, `#monochromeInk`), browse live AST trees and session symbols, and compile/export `.o` object files in the **Object & DWARF** tab.

---

## Installation

### Full Interactive Workbench (`Core` + `UI` + `Tests`)

```smalltalk
Metacello new
	baseline: 'Kaleidoscope';
	repository: 'github://massimo-nocentini/kaleidoscope.st:master/src';
	load.
```

### Headless / Non-UI Images (Pharo 12–15, Stock or Hybrid LLVM-IR VM)

```smalltalk
Metacello new
	baseline: 'Kaleidoscope';
	repository: 'github://massimo-nocentini/kaleidoscope.st:master/src';
	load: 'headless'.
```

---

## Quick Start

### 1. Evaluate Expressions, Recursion, and Mutable `var/in` Loops

```smalltalk
| session result |
session := KaleidoscopeSession new
	optimizationLevel: 3;
	yourself.

result := session evaluate: '
def binary : 1 (x y) y;

def fibi(x)
  if x < 3 then 1
  else
    var a = 1, b = 1, c in
    (for i = 3, i < x, 1 in
       c = a + b :
       a = b :
       b = c) :
    b;

fibi(20)'.

result value.        "=> 6765.0"
result backendUsed.  "=> #orc (when LLVMOrcPlugin is available, else #interpreter)"
result irString.     "=> Clean textual LLVM IR for @kal.fn.fibi and @kal.fn.__anon_expr"
```

### 2. Call Native `<cmath>` and Shared-Library C Functions

Elementary C99 `<cmath>` functions (`sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `atan2`, `sinh`, `cosh`, `tanh`, `asinh`, `acosh`, `atanh`, `exp`, `exp2`, `expm1`, `log`, `log10`, `log2`, `log1p`, `sqrt`, `cbrt`, `hypot`, `pow`, `fmod`, `remainder`, `ldexp`, `scalbn`, `fma`, `floor`, `ceil`, `trunc`, `round`, `rint`, `nearbyint`, `fabs`, `fmin`, `fmax`, `fdim`, `copysign`, `nextafter`) run on both `#orc` and `#interpreter` with <= 1 ULP and IEEE-754 signed-zero parity; POSIX/special `libm` functions (such as Bessel `j0`, `j1`, `y0`, `y1`, `jn`, `yn`, `erf`, `erfc`, `tgamma`, `lgamma`) and custom shared-library symbols run natively on `#orc`.

```smalltalk
| session |
session := KaleidoscopeSession new.
(session evaluate: '
extern sin(x);
extern cos(x);
extern fma(a b c);
fma(sin(0.5), sin(0.5), cos(0.5) * cos(0.5))') value. "=> 1.0"

"On VMs with LLVMOrcPlugin (#orc), call POSIX libm Bessel functions or dlopen (RTLD_LOCAL) libraries:"
"session evaluate: 'extern j0(x); j0(0.0)'." "=> 1.0"
"session loadLibrary: '/path/to/libmymath.so'."
```

### 3. Render High-Resolution Native `-O3` Mandelbrot & Julia Fractals

```smalltalk
| session renderer form |
session := KaleidoscopeSession new
	optimizationLevel: 3;
	yourself.
session evaluate: ((KaleidoscopeExamples presetWithId: #ch6_seahorse_zoom) at: #source).

renderer := KaleidoscopeMandelbrotRenderer new
	session: session;
	kernelFunctionName: 'mandelconverge';
	xMin: -0.752; xMax: -0.738;
	yMin: 0.096;  yMax: 0.108;
	maxIterations: 320;
	width: 640;   height: 480;
	palette: #inferno;
	yourself.

form := renderer renderForm.
```

By default, `KaleidoscopeMandelbrotRenderer` dynamically sizes `effectiveRowsPerTile` from image width and auto-scales its per-tile step budget (`maxTileSteps`); set `renderer maxTileSteps: 500000` (or lower `rowsPerTile:`) when tighter per-tile UI pause bounds are desired on deliberately heavy kernels.

### 4. Compile Standalone `.o` Object Files & DWARF Debug Info (Chapters 8–9)

```smalltalk
| compiler |
compiler := KaleidoscopeObjectCompiler new
	source: 'def average(x y) (x + y) * 0.5;';
	target: #host;        "or #x86_64, #aarch64, #'arm64-apple-darwin', #wasm64"
	optimizationLevel: 2;
	debugInfo: true;
	sourceFilename: 'average.ks';
	sourceDirectory: '/tmp';
	yourself.

compiler writeObjectFile: '/tmp/average.o'.
"Link from C: cc main.c /tmp/average.o -o main && ./main"
```

### 5. Launch the Spec2 Workbench & One-Click Browser `<example>` / `<script>` Methods

Every Chapter 1–9 tutorial preset and Workbench showcase is directly runnable with one click via Pharo's System Browser green play (`#smallDoIt`) icon — or programmatically from a Playground or headless script:

```smalltalk
"Open the interactive Workbench (<script> on KaleidoscopeWorkbenchPresenter class):"
KaleidoscopeWorkbenchPresenter open.

"Or click any of the 5 one-click <example> Workbench showcase launchers:"
KaleidoscopeWorkbenchPresenter exampleOpenNativeMandelbrot.
KaleidoscopeWorkbenchPresenter exampleOpenAsciiMandelbrot.
KaleidoscopeWorkbenchPresenter exampleOpenSeahorseValleyZoom.
KaleidoscopeWorkbenchPresenter exampleOpenJuliaSetFractal.
KaleidoscopeWorkbenchPresenter exampleOpenChapter8And9ObjectAndDwarf.

"Or run any of the 10 headless-safe <example> / <sampleInstance> methods on KaleidoscopeExamples
 (clicking the browser play icon opens an Inspector: the 9 evaluation/fractal examples display the
 custom Spec2 LLVM IR / Fractal Canvas / AST / Eval Summary tabs on KaleidoscopeEvalResult, while
 exampleChapter8And9RelocatableObjectWithDwarf inspects the OrderedDictionary .o & DWARF report;
 calling from code returns the result object directly with zero UI popup):"
KaleidoscopeExamples exampleChapter2And3Polynomials.
KaleidoscopeExamples exampleChapter4ExternMath.
KaleidoscopeExamples exampleChapter5RecursiveFibonacci.
KaleidoscopeExamples exampleChapter6AsciiMandelbrot.
KaleidoscopeExamples exampleChapter6NativeMandelbrot.
KaleidoscopeExamples exampleChapter6SeahorseValleyZoom.
KaleidoscopeExamples exampleChapter7MutableIterativeFibonacci.
KaleidoscopeExamples exampleChapter7JuliaSetFractal.
KaleidoscopeExamples exampleChapter8And9DwarfEvaluation.
KaleidoscopeExamples exampleChapter8And9RelocatableObjectWithDwarf.
```

---

## Package Structure

| Package | Group(s) | Description |
|---|---|---|
| `Kaleidoscope-Core` | `Core`, `headless`, `UI`, `default` | Lexer, AST, precedence parser, `KaleidoscopeCodegen`, `KaleidoscopeObjectCompiler`, `KaleidoscopeSession`, `KaleidoscopeOrcJIT`, `KaleidoscopeInterpreter`, `KaleidoscopeMandelbrotRenderer`, `KaleidoscopeExamples` |
| `Kaleidoscope-Spec` | `UI`, `default` | `KaleidoscopeWorkbenchPresenter`, `KaleidoscopeObjectTabPresenter`, and Spec2 Inspector extensions (`LLVM IR`, `Fractal Canvas`, `Kaleidoscope AST`, `Eval Summary & Output`, `Kaleidoscope Symbols`) |
| `Kaleidoscope-Tests` | `Tests`, `headless`, `default` | Lexer, parser, codegen, Chapter 8 `.o` C-linking & cross-target emission, Chapter 9 DWARF verification, differential `#orc` vs `#interpreter` parity, C FFI, safety guards, and tiled Mandelbrot SUnit suites |
| `Kaleidoscope-Spec-Tests` | `UITests`, `default` | Spec2 Workbench presenter, responsive toolbar, Object & DWARF tab, and Inspector extension SUnit tests |

See [`docs/tutorial-chapters-1-7.md`](docs/tutorial-chapters-1-7.md) and [`docs/tutorial-chapters-8-9.md`](docs/tutorial-chapters-8-9.md) for chapter-by-chapter walkthroughs in Pharo Smalltalk.

---

## License

MIT License — Copyright (c) 2026 Massimo Nocentini.
