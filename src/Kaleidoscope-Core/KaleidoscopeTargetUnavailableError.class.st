"
I am signaled by `KaleidoscopeObjectCompiler` when binary object code (`.o`) cannot be emitted for a target triple only because neither in-process `LLVMOrcPlugin` nor an external `llc` backend for that target is available on the current host (whereas target LLVM IR generation succeeded).
"
Class {
	#name : 'KaleidoscopeTargetUnavailableError',
	#superclass : 'KaleidoscopeCodegenError',
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}
