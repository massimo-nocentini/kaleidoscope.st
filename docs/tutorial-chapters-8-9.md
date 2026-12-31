# Kaleidoscope in Pharo Smalltalk — Chapters 8 & 9 Walkthrough

This guide covers **Chapter 8 (Compiling to Object Code)** and **Chapter 9 (Adding Debug Information)** of the official LLVM Kaleidoscope tutorial in `kaleidoscope.st` and `llvm.st`.

---

## Chapter 8: Compiling to Relocatable Object Code (`.o`)

While `KaleidoscopeSession` mangles interactive JIT functions under `@kal.fn.*` and wraps execution inside isolated runtime guards, `KaleidoscopeObjectCompiler` emits standalone relocatable object files (`.o`) designed to link directly with C, C++, Rust, or WebAssembly toolchains:

1. **Unmangled Exported C ABI Symbols**:
   - Normal functions export under their exact C identifier with `"no-builtins"` protection (`define double @average(double %x, double %y) nounwind "no-builtins"`), so even `def exp(x) x + 41;` exported at `-O2` is never mis-folded as `libm`'s `exp` by LLVM's `TargetLibraryInfo`.
   - User-defined unary and binary operators export under deterministic C-safe identifiers (`__kal_unary_<hex>` and `__kal_binary_<hex>`, e.g., `unary!` → `@__kal_unary_21`, `binary:` → `@__kal_binary_3a`).
   - Top-level anonymous expressions emit `define double @main_expr()` (configurable via `topLevelSymbolName:`) and are omitted automatically when a script contains only `def` / `extern` items.
2. **In-Process `LLVMOrcPlugin` Emission + Cross-Target `llc` Fallback**:
   - On Hybrid Pharo VMs with `LLVMOrcPlugin`, host object bytes are emitted directly in-process via `LLVMOrcEngine >> #compileObjectIR:triple:optLevel:` (`primitiveCompileObject`) with zero subprocess overhead.
   - Multi-target layouts (`#host`, `#x86_64`, `#aarch64`, `#'arm64-apple-darwin'`, `#wasm64`) always populate exact `target triple` and `target datalayout` in pure Smalltalk (`compileToModule` / `compileToIR`), and cross-target `.o` emission falls back automatically to `llc -filetype=obj -relocation-model=pic` when available.

### Linking Kaleidoscope `.o` with a C Driver

```smalltalk
"1. Compile average.ks -> /tmp/average.o from Pharo:"
(KaleidoscopeObjectCompiler new
	source: 'def average(x y) (x + y) * 0.5;';
	optimizationLevel: 2;
	yourself) writeObjectFile: '/tmp/average.o'.
```

```c
/* 2. Link from C (driver.c): cc driver.c /tmp/average.o -o driver && ./driver */
#include <stdio.h>
extern double average(double, double);

int main(void) {
    printf("average of 3.0 and 4.0 = %.1f\n", average(3.0, 4.0));
    return 0;
}
```

### Cross-Compiling to AArch64, Apple Silicon Mach-O, and WebAssembly64

```smalltalk
#( #x86_64 #aarch64 #'arm64-apple-darwin' #wasm64 ) collect: [ :target |
	| bytes |
	bytes := (KaleidoscopeObjectCompiler new
		source: 'def average(x y) (x + y) * 0.5;';
		target: target;
		optimizationLevel: 2;
		yourself) compileToObjectBytes.
	target -> (KaleidoscopeObjectCompiler detectObjectFormat: bytes) ].
"=> {#x86_64->'ELF64'. #aarch64->'ELF64'. #'arm64-apple-darwin'->'Mach-O 64'. #wasm64->'Wasm Object'}"
```

---

## Chapter 9: DWARF Debug Information (`!DICompileUnit`, `!DISubprogram`, `!DILocalVariable`, `!DILocation`)

`llvm.st` provides reusable DWARF v4 / Debug Info v3 metadata builders on `LLVMModule`, `LLVMFunction`, `LLVMBasicBlock`, and `LLVMIRBuilder`:

- `LLVMModule >> #addDwarfFileNamed:directory:` (`!DIFile`, escaped and deduplicated)
- `LLVMModule >> #enableDwarfCompileUnitFileId:producer:isOptimized:` (`distinct !DICompileUnit`, `!llvm.dbg.cu`, and deduplicated `Dwarf Version = 4` / `Debug Info Version = 3` in `!llvm.module.flags`)
- `LLVMModule >> #ensureDwarfDoubleType` (`!DIBasicType(name: "double", size: 64, encoding: DW_ATE_float)`)
- `LLVMModule >> #addDwarfSubroutineTypeIds:` (`!DISubroutineType`)
- `LLVMModule >> #addDwarfSubprogramNamed:linkageName:fileId:line:typeId:unitId:isLocal:isOptimized:` (`distinct !DISubprogram`) + `LLVMFunction >> #debugSubprogramId:`
- `LLVMModule >> #addDwarfLocalVariableNamed:argIndex:scopeId:fileId:line:typeId:` (`arg: k` for 1-based formal parameters; omitted for `var/in` and `for` local variables)
- `LLVMModule >> #ensureDwarfLocationLine:column:scopeId:` (`!DILocation`, deduplicated)
- `LLVMIRBuilder >> #currentDebugLocationId:` / `#clearDebugLocation` (attaching `, !dbg !<id>` to body instructions and terminators while keeping entry-block `entryAlloca:` prologue slots free of `!dbg`, matching upstream Chapter 9 `KSDbgInfo.emitLocation(nullptr)`)
- `LLVMIRBuilder >> #dbgDeclareAlloca:variableId:locationId:` (`@llvm.dbg.declare`)

### Enabling DWARF in `KaleidoscopeSession` and `KaleidoscopeObjectCompiler`

```smalltalk
| session result objBytes |
session := KaleidoscopeSession new
	optimizationLevel: 0;
	debugInfo: true;
	sourceFilename: 'fib_debug.ks';
	sourceDirectory: '/tmp';
	yourself.

result := session evaluate: '
def binary : 1 (x y) y;
def fibi(x)
  if x < 3 then 1
  else
    var a = 1, b = 1, c in
    (for i = 3, i < x, 1 in
       c = a + b : a = b : b = c) :
    b;
fibi(10)'.

result value.    "=> 55.0 (verified at both -O0 and -O3 on #orc and #interpreter)"
result irString. "=> LLVM IR with !llvm.dbg.cu, distinct !DISubprogram, !DILocalVariable, and !DILocation"

objBytes := session compileSourceToObjectBytes: '' target: #host.
KaleidoscopeObjectCompiler objectHasDwarfDebugSections: objBytes. "=> true (.debug_info & .debug_line)"
```

In `KaleidoscopeWorkbenchPresenter open`, check **`DWARF -g`** in the top toolbar to inspect live DWARF metadata in the **LLVM IR** tab and click **`Compile .o`** to inspect `.debug_info` / `.debug_line` sections or export `.o` files in the **Object & DWARF** tab.
