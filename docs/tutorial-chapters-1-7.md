# Kaleidoscope in Pharo Smalltalk — Chapters 1 to 7 Walkthrough

This guide walks through every chapter of LLVM's classic **Kaleidoscope** compiler tutorial using `kaleidoscope.st` and `llvm.st` inside Pharo Smalltalk.

---

## Chapter 1: Lexical Analysis & 1-Based Source Spans

`KaleidoscopeLexer` scans source strings into `KaleidoscopeToken` objects carrying 1-based `KaleidoscopeSourceLocation` (`line:column`):

- `#` comments skip to `\n`, `\r\n`, `\r`, or EOF.
- All 10 keywords (`def`, `extern`, `if`, `then`, `else`, `for`, `in`, `binary`, `unary`, `var`) are recognized directly.
- Every non-alphanumeric ASCII operator (`+ - * / < > = ! : | & % ^ ~ ? @ ( ) , ;`) lexes as a single character so chained unary expressions such as `!!x` and `- -x` compose without ambiguity.
- Malformed numbers such as `1.2.3` or standalone `.` signal `KaleidoscopeSyntaxError` with exact `line` and `column`.

```smalltalk
KaleidoscopeLexer tokenize: '
# Compute fib step
def next_fib(a b)
  a + b
'.
```

---

## Chapter 2: Abstract Syntax Tree & Operator-Precedence Parsing

`KaleidoscopeParser` parses scripts of `def`, `extern`, and top-level expressions (separated by optional `;`) into `KaleidoscopeASTNode` trees:

- Built-in operator precedences: `'=' -> 2`, `'<' -> 10`, `'+' -> 20`, `'-' -> 20`, `'*' -> 40`, `'/' -> 40`.
- Every binary operator (including `=`) is left-associative in `parseBinOpRHS:lhs:`.
- Top-level expressions wrap into 0-argument anonymous `KaleidoscopeFunctionNode`s named `__anon_expr`.

```smalltalk
| nodes |
nodes := KaleidoscopeParser parseScript: 'def hypot_sq(x y) x * x + y * y; hypot_sq(3, 4)'.
nodes first inspect. "Opens the Kaleidoscope AST tree tab in Spec2 Inspector"
```

---

## Chapter 3: Generating Canonical LLVM IR (`KaleidoscopeCodegen`)

`KaleidoscopeCodegen` lowers `KaleidoscopeASTNode`s to an `LLVMModule` (`llvm.st`):

- Every user function `foo` is mangled as `@kal.fn.foo` so LLVM's `TargetLibraryInfo` never folds user functions like `def exp(x)` or `def memset(a b c)` as C library functions at `-O1..-O3`.
- Only `extern` C prototypes keep their raw C symbol names (`declare double @sin(double)`), opting the module into `!llvmir.orc.extern_c` via `LLVMModule >> #enableExternalCFunctions`.
- Numeric literals emit exact 64-bit IEEE-754 hex constants via `LLVMValue f64:`.

```smalltalk
| module |
module := KaleidoscopeCodegen compileScriptToModule: '
extern sin(x);
def wave(t) sin(t) * 2.0 + 1.0;
wave(1.5707963267948966)'.
module printIR.
```

---

## Chapter 4: Live LLVM 23 ORC JIT, External C Libraries & Differential Interpreter

`KaleidoscopeSession` coordinates stateful interactive evaluation across optimization levels `-O0` through `-O3`:

- When `LLVMOrcEngine isAvailable` is true, `KaleidoscopeOrcJIT` compiles a self-contained primitive module via `compilePrimitiveIR:symbol:name:optLevel:`, invokes it directly with zero method-cache flush via `invokePrimitiveUnit:...`, and retires the compiled unit inside `ensure:`.
- When running on stock Pharo 12–15 or WebAssembly without `LLVMOrcPlugin`, `KaleidoscopeSession` automatically selects `KaleidoscopeInterpreter`, which implements exact IEEE-754 floating-point semantics (`fcmp ult`, `fcmp one`, non-trapping division by `0.0`, and elementary C99 `<cmath>` functions with `<= 1` ULP and signed-zero parity).
- `extern putchard(x)` and `extern printd(x)` capture output chronologically into bounded native buffers using saturating `@llvm.fptosi.sat.i32.f64`.

```smalltalk
| session res |
session := KaleidoscopeSession new
	optimizationLevel: 3;
	yourself.

res := session evaluate: '
extern putchard(c);
extern printd(x);
extern atan2(y x);
putchard(80); putchard(73); putchard(61);
printd(atan2(0.0, -1.0))'.

res output. "=> 'PI=3.141592653589793\n'"
```

You can also load custom shared libraries or bind raw C function pointers:

```smalltalk
"session loadLibrary: '/path/to/libcustom.so'."
"session registerExternalSymbol: 'my_c_kernel' address: fnPtrInteger."
```

---

## Chapter 5: Control Flow (`if/then/else` & `for/in` Loops)

- `if cond then a else b` compares `cond` with `fcmp one double %cond, 0.0` and merges branches with an SSA `phi double` node using the actual post-nested-branch basic blocks.
- `for i = start, endCond [, step] in body` evaluates `body`, `step` (default `1.0`), and `endCond` **before** incrementing the loop variable, matching upstream LLVM `Chapter 7/toy.cpp`.
- Both `KaleidoscopeOrcJIT` and `KaleidoscopeInterpreter` enforce `session maxCallDepth` (default `2048`), native stack-frame budget `session maxStackBytes` (default `1,048,576` bytes on `#orc`), and a unified execution-step budget `session maxLoopSteps` (default `10,000,000`, counting both function calls and `for`-loop iterations), signaling `KaleidoscopeExecutionLimitError` instead of overflowing the stack or hanging the VM.

```smalltalk
| session |
session := KaleidoscopeSession new.
(session evaluate: '
def fib(n)
  if n < 3 then 1
  else fib(n - 1) + fib(n - 2);
fib(12)') value. "=> 144.0"
```

---

## Chapter 6: User-Defined Unary & Binary Operators + Mandelbrot Set

Users can extend Kaleidoscope's syntax at runtime with new unary and binary operators:

- `def unary!(v) ...` defines unary `!`.
- `def binary : 1 (x y) y;` defines sequencing `:` at precedence `1` (omitting precedence defaults to `30`; valid precedences are `1..100`).
- Built-in `= < + - *` always keep their built-in meanings; `/` and unary `-` dispatch to user `binary/` or `unary-` if defined and fall back to `fdiv` and `0.0 - v` otherwise.

```smalltalk
| session |
session := KaleidoscopeSession new optimizationLevel: 3; yourself.
(session evaluate: ((KaleidoscopeExamples presetWithId: #ch6_ascii_mandelbrot) at: #source)) output.
```

For high-resolution 32-bit `Form` bitmaps, `KaleidoscopeMandelbrotRenderer` compiles a single reusable `-O3` native tile kernel (`rowsPerTile: 16`, dynamically reduced on wide canvases and yielding between tiles; `maxTileSteps:` auto-scales by tile pixel count and can be lowered explicitly when tighter per-tile UI pause bounds are desired on deliberately heavy kernels):

```smalltalk
| session form |
session := KaleidoscopeSession new optimizationLevel: 3; yourself.
session evaluate: ((KaleidoscopeExamples presetWithId: #ch6_native_mandelbrot) at: #source).
form := (KaleidoscopeMandelbrotRenderer new
	session: session;
	kernelFunctionName: 'mandelconverge';
	width: 480;
	height: 360;
	palette: #classicTwilight;
	yourself) renderForm.
```

---

## Chapter 7: Mutable Variables (`var/in` & Entry-Block `alloca`s)

Function parameters, `for` induction variables, and `var a = init1, b = init2 in body` local variables allocate `alloca double, align 8` slots in the function's entry block (`LLVMIRBuilder >> #entryAlloca:name:align:`) so LLVM's `mem2reg` (`PromoteMemoryToRegister`) pass promotes them cleanly to SSA registers at `-O1..-O3`:

- `var` bindings evaluate sequentially left-to-right (`var a = 1, b = a + 2` sees `a = 1`, while `var a = a + 1` reads outer `a` before shadowing it) and restore outer bindings in reverse order on exit.

```smalltalk
| session form |
session := KaleidoscopeSession new optimizationLevel: 3; yourself.
session evaluate: ((KaleidoscopeExamples presetWithId: #ch7_julia_fractal) at: #source).
form := (KaleidoscopeMandelbrotRenderer new
	session: session;
	kernelFunctionName: 'juliaconverge';
	xMin: -1.6; xMax: 1.6;
	yMin: -1.1; yMax: 1.1;
	maxIterations: 220;
	width: 480; height: 320;
	palette: #ocean;
	yourself) renderForm.
```
