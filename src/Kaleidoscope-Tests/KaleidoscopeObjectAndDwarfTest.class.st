Class {
	#name : 'KaleidoscopeObjectAndDwarfTest',
	#superclass : 'TestCase',
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'helpers' }
KaleidoscopeObjectAndDwarfTest >> findCCompilerOrNil [

	#( '/usr/bin/cc' '/usr/bin/gcc' '/usr/bin/clang' '/bin/cc' ) do: [ :p |
		p asFileReference exists ifTrue: [ ^ p ] ].
	^ nil
]

{ #category : 'helpers' }
KaleidoscopeObjectAndDwarfTest >> runShellCommand: aCommandString [

	| libC |
	libC := Smalltalk globals at: #LibC ifAbsent: [ ^ nil ].
	^ libC uniqueInstance system: aCommandString
]

{ #category : 'helpers' }
KaleidoscopeObjectAndDwarfTest >> shellQuote: aString [

	^ '''' , (aString asString copyReplaceAll: '''' with: '''\''''') , ''''
]

{ #category : 'tests' }
KaleidoscopeObjectAndDwarfTest >> testChapter8EmitsObjectFilesLinksWithCDriverAndCrossCompilesTargets [

	| src compiler ir irWithMain hostBytes tmpDir objFile driverFile binFile outFile ccBin rc outText soFile freshSession crossSpecs llcBin |
	src :=
		'def unary!(v) if v then 0 else 1;' , String lf
		, 'def binary : 1 (a b) b;' , String lf
		, 'def average(x y) (x + y) * 0.5;' , String lf
		, 'def exp(x) x + 41;' , String lf
		, 'def call_my_exp() (!0) : exp(0);'.

	compiler := KaleidoscopeObjectCompiler new
		            source: src;
		            optimizationLevel: 2;
		            yourself.
	ir := compiler compileToIR.

	"1. Unmangled exported C symbols with nounwind ""no-builtins"", C-safe operator mangling, and omitted @main_expr when no top-level expr"
	self assert: (ir includesSubstring: 'define double @average(double %x, double %y) nounwind "no-builtins"').
	self assert: (ir includesSubstring: 'define double @exp(double %x) nounwind "no-builtins"').
	self assert: (ir includesSubstring: 'define double @call_my_exp() nounwind "no-builtins"').
	self assert: (ir includesSubstring: 'define double @__kal_unary_21(').
	self assert: (ir includesSubstring: 'define double @__kal_binary_3a(').
	self deny: (ir includesSubstring: '@main_expr').
	self deny: (ir includesSubstring: '@__kal_depth').
	self deny: (ir includesSubstring: '@__kal_steps').

	"Top-level anonymous expression emits @main_expr when present"
	irWithMain := (KaleidoscopeObjectCompiler new
		               source: 'def average(x y) (x + y) * 0.5; average(10, 20)';
		               optimizationLevel: 2;
		               yourself) compileToIR.
	self assert: (irWithMain includesSubstring: 'define double @main_expr() nounwind "no-builtins"').

	"Reserved prefixes and control characters must be rejected cleanly in C-ABI object export mode"
	self
		should: [ (KaleidoscopeObjectCompiler new source: 'def llvmir_bad(x) x') compileToIR ]
		raise: KaleidoscopeCodegenError.
	#( '__pharo_orc_bad' 'llvmir_bad' '__kal_bad' ) do: [ :badSym |
		self
			should: [
				(KaleidoscopeObjectCompiler new
					 source: '1 + 2';
					 topLevelSymbolName: badSym) compileToIR ]
			raise: KaleidoscopeCodegenError ].
	self
		should: [
			(KaleidoscopeCodegen new
				 exportCABI: true;
				 yourself) emitModuleForNodes: {
					(KaleidoscopeFunctionNode
						 prototype: (KaleidoscopePrototypeNode
								  normalNamed: 'bad' , (String with: (Character value: 1))
								  argumentNames: #( 'x' )
								  at: nil)
						 body: (KaleidoscopeNumberExprNode value: 1.0 at: nil)
						 at: nil) } ]
		raise: KaleidoscopeCodegenError.

	"2. Host .o emission + real C driver linking & execution (verifying average(3,4)==3.5 and exp(0)==41.0 at -O2!)"
	(KaleidoscopeSession isOrcExecutionAvailable or: [
		 KaleidoscopeObjectCompiler findLlcExecutable notNil ]) ifTrue: [
		tmpDir := FileLocator temp / ('kal_ch8_test_' , UUID new asString36).
		tmpDir ensureCreateDirectory.
		[
			objFile := compiler writeObjectFile: tmpDir / 'average.o'.
			self assert: objFile exists.
			hostBytes := objFile binaryReadStreamDo: [ :s | s contents ].
			self assert: hostBytes size > 64.
			self assert: (#( 'ELF64' 'Mach-O 64' ) includes:
					 (KaleidoscopeObjectCompiler detectObjectFormat: hostBytes)).

			ccBin := self findCCompilerOrNil.
			ccBin ifNotNil: [
				driverFile := tmpDir / 'driver.c'.
				binFile := tmpDir / 'driver_bin'.
				outFile := tmpDir / 'driver_out.txt'.
				driverFile writeStreamDo: [ :s |
					s
						nextPutAll: '#include <stdio.h>'; lf;
						nextPutAll: 'extern double average(double, double);'; lf;
						nextPutAll: 'extern double exp(double);'; lf;
						nextPutAll: 'extern double call_my_exp(void);'; lf;
						nextPutAll: 'int main(void) {'; lf;
						nextPutAll: '  volatile double z = 0.0;'; lf;
						nextPutAll: '  printf("avg=%.1f exp=%.1f inner=%.1f\n", average(3.0, 4.0), exp(z), call_my_exp());'; lf;
						nextPutAll: '  return 0;'; lf;
						nextPutAll: '}'; lf ].
				rc := self runShellCommand:
					      (self shellQuote: ccBin) , ' ' , (self shellQuote: driverFile fullName)
					      , ' ' , (self shellQuote: objFile fullName)
					      , ' -o ' , (self shellQuote: binFile fullName).
				rc ifNotNil: [
					self assert: rc equals: 0.
					rc := self runShellCommand:
						      (self shellQuote: binFile fullName) , ' > ' , (self shellQuote: outFile fullName).
					self assert: rc equals: 0.
					outText := outFile contents trimBoth.
					self assert: outText equals: 'avg=3.5 exp=41.0 inner=41.0' ].

				KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
					soFile := tmpDir / 'libch8_avg.so'.
					rc := self runShellCommand:
						      (self shellQuote: ccBin) , ' -shared ' , (self shellQuote: objFile fullName)
						      , ' -o ' , (self shellQuote: soFile fullName).
					(rc notNil and: [ rc = 0 ]) ifTrue: [
						freshSession := KaleidoscopeSession new backend: #orc; yourself.
						[
							freshSession loadLibrary: soFile fullName.
							self
								assert: (freshSession evaluate: 'extern average(a b); average(3.0, 4.0)') value
								equals: 3.5 ]
							ensure: [ freshSession dispose ] ] ] ] ]
			ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ] ].

	"3. Offline target triple/datalayout IR generation + cross-target .o emission (x86_64, aarch64, arm64-apple-darwin, wasm64)"
	crossSpecs := {
		              { #x86_64. 'x86_64-unknown-linux-gnu' }.
		              { #aarch64. 'aarch64-unknown-linux-gnu' }.
		              { #'arm64-apple-darwin'. 'arm64-apple-darwin' }.
		              { #wasm64. 'wasm64-unknown-unknown' } }.
	crossSpecs do: [ :pair |
		| crossMod crossIR |
		crossMod := (KaleidoscopeObjectCompiler new
			             source: 'def average(x y) (x + y) * 0.5;';
			             target: pair first;
			             optimizationLevel: 2;
			             yourself) compileToModule.
		self assert: crossMod targetTriple equals: pair second.
		self assert: crossMod targetDataLayout notNil.
		self assert: crossMod targetDataLayout isNotEmpty.
		crossIR := crossMod printIR.
		self assert: (crossIR includesSubstring: 'target triple = "' , pair second , '"').
		self assert: (crossIR includesSubstring: 'target datalayout = "') ].

	llcBin := KaleidoscopeObjectCompiler findLlcExecutable.
	llcBin ifNotNil: [
		| aarchBytes machOBytes wasmBytes |
		aarchBytes := (KaleidoscopeObjectCompiler new
			               source: 'def average(x y) (x + y) * 0.5;';
			               target: #aarch64;
			               optimizationLevel: 2;
			               yourself) compileToObjectBytes.
		self assert: (aarchBytes copyFrom: 1 to: 6) equals: #[ 16r7F 16r45 16r4C 16r46 2 1 ].
		"ELF64 e_machine at 1-based bytes 19..20 little-endian == 183 (EM_AARCH64)"
		self assert: (aarchBytes unsignedShortAt: 19) equals: 183.
		self assert: (KaleidoscopeObjectCompiler detectObjectFormat: aarchBytes) equals: 'ELF64'.

		machOBytes := (KaleidoscopeObjectCompiler new
			               source: 'def average(x y) (x + y) * 0.5;';
			               target: #'arm64-apple-darwin';
			               optimizationLevel: 2;
			               yourself) compileToObjectBytes.
		"Mach-O 64 MH_MAGIC_64 == 16rFEEDFACF little-endian, CPU_TYPE_ARM64 == 16r0100000C"
		self assert: (machOBytes unsignedLongAt: 1) equals: 16rFEEDFACF.
		self assert: (machOBytes unsignedLongAt: 5) equals: 16r0100000C.
		self assert: (KaleidoscopeObjectCompiler detectObjectFormat: machOBytes) equals: 'Mach-O 64'.

		wasmBytes := (KaleidoscopeObjectCompiler new
			              source: 'def average(x y) (x + y) * 0.5;';
			              target: #wasm64;
			              optimizationLevel: 2;
			              yourself) compileToObjectBytes.
		self assert: (wasmBytes copyFrom: 1 to: 8) equals: #[ 0 97 115 109 1 0 0 0 ].
		self assert: (KaleidoscopeObjectCompiler detectObjectFormat: wasmBytes) equals: 'Wasm Object' ]
]

{ #category : 'tests' }
KaleidoscopeObjectAndDwarfTest >> testChapter9EmitsDwarfCompileUnitSubprogramsVariablesAndLineLocations [

	| script interpSession interpRes ir fibiFn entryAllocas bodyNonPrologue noDebugRes objCompiler objBytes dwarfdump tmpDir objFile dumpFile rc dumpText |
	script :=
		'def binary : 1 (x y) y;' , String lf
		, 'def fibi(x)' , String lf
		, '  if x < 3 then' , String lf
		, '    1' , String lf
		, '  else' , String lf
		, '    var a = 1, b = 1, c in' , String lf
		, '    (for i = 3, i < x, 1 in' , String lf
		, '       c = a + b :' , String lf
		, '       a = b :' , String lf
		, '       b = c) :' , String lf
		, '    b;' , String lf
		, 'fibi(10)'.

	"1. KaleidoscopeSession with debugInfo: true emits full Chapter 9 DWARF IR metadata"
	interpSession := KaleidoscopeSession new
		                 backend: #interpreter;
		                 optimizationLevel: 0;
		                 debugInfo: true;
		                 sourceFilename: 'fib_debug.ks';
		                 sourceDirectory: '/tmp';
		                 yourself.
	self assert: interpSession debugInfo.
	self assert: interpSession sourceFilename equals: 'fib_debug.ks'.
	self assert: interpSession sourceDirectory equals: '/tmp'.

	interpRes := interpSession evaluate: script.
	self assert: interpRes value equals: 55.0.
	ir := interpRes irString.
	self assert: (ir includesSubstring: '!llvm.dbg.cu = !{!').
	self assert: (ir includesSubstring: 'distinct !DICompileUnit(').
	self assert: (ir includesSubstring: '!DIFile(filename: "fib_debug.ks", directory: "/tmp")').
	self assert: (ir includesSubstring: 'distinct !DISubprogram(name: "fibi", linkageName: "kal.fn.fibi"').
	self assert: (ir includesSubstring: '!DILocalVariable(name: "x", arg: 1,').
	self assert: (ir includesSubstring: '!DILocalVariable(name: "a", scope: !').
	self assert: (ir includesSubstring: '!DILocalVariable(name: "b", scope: !').
	self assert: (ir includesSubstring: '!DILocalVariable(name: "c", scope: !').
	self assert: (ir includesSubstring: '!DILocalVariable(name: "i", scope: !').
	self deny: (ir includesSubstring: '!DILocalVariable(name: "a", arg:').
	self deny: (ir includesSubstring: '!DILocalVariable(name: "i", arg:').
	self assert: (ir includesSubstring: 'call void @llvm.dbg.declare(').
	self assert: (ir includesSubstring: '!DILocation(line: 2,').
	self assert: (ir includesSubstring: '!DILocation(line: 3,').
	self assert: (ir includesSubstring: '!DILocation(line: 8,').

	fibiFn := (KaleidoscopeCodegen new
		           debugInfo: true;
		           sourceFilename: 'fib_debug.ks';
		           sourceDirectory: '/tmp';
		           emitModuleForNodes: (KaleidoscopeParser parseScript: script))
		          functions detect: [ :f | f name = 'kal.fn.fibi' ].
	self assert: fibiFn debugSubprogramId notNil.
	entryAllocas := fibiFn blocks first instructions select: [ :ins |
		                ins includesSubstring: '= alloca double' ].
	self assert: entryAllocas size >= 5.
	self assert: (entryAllocas allSatisfy: [ :ins | (ins includesSubstring: '!dbg') not ]).
	bodyNonPrologue := fibiFn blocks second instructions.
	self assert: bodyNonPrologue notEmpty.
	self assert: (bodyNonPrologue allSatisfy: [ :ins | ins includesSubstring: ', !dbg !' ]).

	"Default debugInfo: false omits all DWARF metadata"
	noDebugRes := (KaleidoscopeSession new backend: #interpreter; yourself) evaluate: script.
	self assert: noDebugRes value equals: 55.0.
	self deny: (noDebugRes irString includesSubstring: '!llvm.dbg.cu').

	"2. KaleidoscopeSession with debugInfo: true executes identically on #orc at both -O0 and -O3"
	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		#( 0 3 ) do: [ :opt |
			| orcSession orcRes |
			orcSession := KaleidoscopeSession new
				              backend: #orc;
				              optimizationLevel: opt;
				              debugInfo: true;
				              sourceFilename: 'fib_debug.ks';
				              sourceDirectory: '/tmp';
				              yourself.
			[
				orcRes := orcSession evaluate: script.
				self assert: orcRes value equals: 55.0.
				self assert: (orcRes executionIRString includesSubstring: '!llvm.dbg.cu = !{!') ]
				ensure: [ orcSession dispose ] ] ].

	"3. KaleidoscopeObjectCompiler with debugInfo: true emits .o with .debug_info and .debug_line DWARF sections"
	(KaleidoscopeSession isOrcExecutionAvailable or: [
		 KaleidoscopeObjectCompiler findLlcExecutable notNil ]) ifTrue: [
		objCompiler := KaleidoscopeObjectCompiler new
			               source: script;
			               optimizationLevel: 0;
			               debugInfo: true;
			               sourceFilename: 'fib_debug.ks';
			               sourceDirectory: '/tmp';
			               yourself.
		objBytes := objCompiler compileToObjectBytes.
		self assert: (KaleidoscopeObjectCompiler objectHasDwarfDebugSections: objBytes).

		dwarfdump := KaleidoscopeObjectCompiler findLlvmDwarfdumpExecutable.
		dwarfdump ifNotNil: [
			tmpDir := FileLocator temp / ('kal_ch9_dwarf_' , UUID new asString36).
			tmpDir ensureCreateDirectory.
			[
				objFile := tmpDir / 'fib_debug.o'.
				dumpFile := tmpDir / 'dwarfdump.txt'.
				objFile binaryWriteStreamDo: [ :s | s nextPutAll: objBytes ].
				rc := self runShellCommand:
					      (self shellQuote: dwarfdump) , ' --debug-info '
					      , (self shellQuote: objFile fullName) , ' > '
					      , (self shellQuote: dumpFile fullName).
				rc ifNotNil: [
					self assert: rc equals: 0.
					dumpText := dumpFile contents.
					self assert: (dumpText includesSubstring: 'DW_TAG_compile_unit').
					self assert: (dumpText includesSubstring: 'DW_TAG_subprogram').
					self assert: (dumpText includesSubstring: 'DW_TAG_formal_parameter').
					self assert: (dumpText includesSubstring: 'DW_TAG_variable').
					self assert: (dumpText includesSubstring: 'fib_debug.ks').
					self assert: (dumpText includesSubstring: 'fibi') ] ]
				ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ] ] ]
]

{ #category : 'tests' }
KaleidoscopeObjectAndDwarfTest >> testChapter9DwarfScopesShadowedVariablesEscapesPathsAndPassesDwarfdumpVerify [

	| script specialFile specialDir zeroLocFn zeroMod zeroIR interpRes dwarfdump countOccurrences |
	specialFile := 'my "quoted" \ file.ks'.
	specialDir := '/tmp/dir "with" \ spaces'.
	script :=
		'def unary!(v) if v then 0 else 1;' , String lf
		, 'def binary : 1 (x y) y;' , String lf
		, 'def shadow_probe(a)' , String lf
		, '  var a = a + 1, a = a + 2 in' , String lf
		, '  ((for i = 1, i < 3, 1 in a = a + i) : (for i = 1, i < 3, 1 in a = a + i) : (!0) + a);' , String lf
		, 'shadow_probe(10)'.

	countOccurrences := [ :haystack :needle |
		                    | cnt pos |
		                    cnt := 0.
		                    pos := 1.
		                    [
			                    pos := haystack findString: needle startingAt: pos.
			                    pos > 0 ] whileTrue: [
			                    cnt := cnt + 1.
			                    pos := pos + needle size ].
		                    cnt ].

	"1. Zero/nil source coordinates clamp to line >= 1, column >= 1"
	zeroLocFn := KaleidoscopeFunctionNode
		             prototype: (KaleidoscopePrototypeNode
				              normalNamed: 'zero_loc_fn'
				              argumentNames: #( 'x' )
				              at: (KaleidoscopeSourceLocation line: 0 column: 0))
		             body: (KaleidoscopeVarInExprNode
				              bindings: { ('x' -> (KaleidoscopeNumberExprNode
						               value: 7.0
						               at: (KaleidoscopeSourceLocation line: 0 column: 0))) }
				              body: (KaleidoscopeVariableExprNode name: 'x' at: nil)
				              at: (KaleidoscopeSourceLocation line: 0 column: 0))
		             at: (KaleidoscopeSourceLocation line: 0 column: 0).
	zeroMod := (KaleidoscopeCodegen new
		            debugInfo: true;
		            sourceFilename: specialFile;
		            sourceDirectory: specialDir;
		            yourself) emitModuleForNodes: { zeroLocFn }.
	zeroIR := zeroMod printIR.
	self deny: (zeroIR includesSubstring: 'line: 0').
	self deny: (zeroIR includesSubstring: 'column: 0').
	self assert: (zeroIR includesSubstring: 'distinct !DILexicalBlock(').

	"2. Interpreter + #orc (-O0 and -O3) with debugInfo: true and special quotes/backslashes/spaces in filename & directory"
	interpRes := (KaleidoscopeSession new
		              backend: #interpreter;
		              optimizationLevel: 0;
		              debugInfo: true;
		              sourceFilename: specialFile;
		              sourceDirectory: specialDir;
		              yourself) evaluate: script.
	self assert: interpRes value equals: 26.0.
	self assert: (interpRes irString includesSubstring: 'distinct !DILexicalBlock(').
	self assert: (interpRes irString includesSubstring:
			 '!DIFile(filename: "my \22quoted\22 \5C file.ks", directory: "/tmp/dir \22with\22 \5C spaces")').

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		#( 0 3 ) do: [ :opt |
			| orcSession orcRes |
			orcSession := KaleidoscopeSession new
				              backend: #orc;
				              optimizationLevel: opt;
				              debugInfo: true;
				              sourceFilename: specialFile;
				              sourceDirectory: specialDir;
				              yourself.
			[
				orcRes := orcSession evaluate: script.
				self assert: orcRes value equals: 26.0.
				self assert: (orcRes executionIRString includesSubstring: 'distinct !DILexicalBlock(') ]
				ensure: [ orcSession dispose ] ] ].

	"3. Compile .o at -O0 and -O3, verify 100% DWARF spec compliance via llvm-dwarfdump --verify, and check shadowed variable DIEs"
	(KaleidoscopeSession isOrcExecutionAvailable or: [
		 KaleidoscopeObjectCompiler findLlcExecutable notNil ]) ifTrue: [
		| bytesO0 bytesO3 tmpDir objO0 objO3 verifyOut dumpOut rc |
		bytesO0 := (KaleidoscopeObjectCompiler new
			            source: script;
			            optimizationLevel: 0;
			            debugInfo: true;
			            sourceFilename: specialFile;
			            sourceDirectory: specialDir;
			            yourself) compileToObjectBytes.
		bytesO3 := (KaleidoscopeObjectCompiler new
			            source: script;
			            optimizationLevel: 3;
			            debugInfo: true;
			            sourceFilename: specialFile;
			            sourceDirectory: specialDir;
			            yourself) compileToObjectBytes.
		self assert: (KaleidoscopeObjectCompiler objectHasDwarfDebugSections: bytesO0).
		self assert: (KaleidoscopeObjectCompiler objectHasDwarfDebugSections: bytesO3).

		dwarfdump := KaleidoscopeObjectCompiler findLlvmDwarfdumpExecutable.
		dwarfdump ifNotNil: [
			tmpDir := FileLocator temp / ('kal_ch9_verify_' , UUID new asString36).
			tmpDir ensureCreateDirectory.
			[
				objO0 := tmpDir / 'shadow_o0.o'.
				objO3 := tmpDir / 'shadow_o3.o'.
				verifyOut := tmpDir / 'verify.txt'.
				dumpOut := tmpDir / 'debug_info.txt'.
				objO0 binaryWriteStreamDo: [ :s | s nextPutAll: bytesO0 ].
				objO3 binaryWriteStreamDo: [ :s | s nextPutAll: bytesO3 ].

				{ objO0. objO3 } do: [ :oRef |
					rc := self runShellCommand:
						      (self shellQuote: dwarfdump) , ' --verify '
						      , (self shellQuote: oRef fullName) , ' > '
						      , (self shellQuote: verifyOut fullName) , ' 2>&1'.
					rc ifNotNil: [
						self
							assert: rc = 0
							description: 'llvm-dwarfdump --verify failed: ' , verifyOut contents.
						self assert: (verifyOut contents includesSubstring: 'No errors.') ] ].

				rc := self runShellCommand:
					      (self shellQuote: dwarfdump) , ' --debug-info '
					      , (self shellQuote: objO0 fullName) , ' > '
					      , (self shellQuote: dumpOut fullName).
				rc ifNotNil: [
					| infoText |
					self assert: rc equals: 0.
					infoText := dumpOut contents.
					self assert: (infoText includesSubstring: 'DW_TAG_lexical_block').
					self assert: (infoText includesSubstring: 'unary!').
					self assert: (infoText includesSubstring: 'binary:').
					"1 formal parameter 'a' + 2 nested shadowed local 'a' variables = 3 DIEs named 'a'"
					self
						assert: (countOccurrences value: infoText value: 'DW_AT_name	("a")')
						equals: 3.
					"2 consecutive 'for i = ...' loops on line 5 = 2 distinct DIEs named 'i'"
					self
						assert: (countOccurrences value: infoText value: 'DW_AT_name	("i")')
						equals: 2 ] ]
				ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ] ] ]
]

{ #category : 'tests' }
KaleidoscopeObjectAndDwarfTest >> testChapter8HardensCorruptObjectInspectionLlcShellSafetySessionCustomExternsAndStandaloneIO [

	| truncElf corruptUtf8Elf beforeTmpDirs llcBin tmpDir quotedObj standaloneCompiler standaloneIR ccBin customSession customCompiler customIR |
	"1. Empty, short, non-ByteArray, truncated e_shoff, out-of-bounds sh_name, and invalid-UTF8 .shstrtab inputs never crash"
	{ nil. 'notBytes'. #[  ]. #[ 16r7F 16r45 16r4C ]. #[ 16r7F 16r45 16r4C 16r46 ] } do: [ :probe |
		self assert: (#( 'Unknown' 'ELF32' ) includes: (KaleidoscopeObjectCompiler detectObjectFormat: probe)).
		self assert: (KaleidoscopeObjectCompiler elf64SectionNamesIn: probe) equals: #(  ).
		self assert: (KaleidoscopeObjectCompiler objectSectionNames: probe) equals: #(  ).
		self deny: (KaleidoscopeObjectCompiler objectHasDwarfDebugSections: probe) ].

	"Truncated 64-byte ELF64 header claiming e_shoff = 4096 past end of buffer"
	truncElf := ByteArray new: 64 withAll: 0.
	truncElf replaceFrom: 1 to: 6 with: #[ 16r7F 16r45 16r4C 16r46 2 1 ] startingAt: 1.
	truncElf unsignedLongLongAt: 41 put: 4096.
	truncElf unsignedShortAt: 59 put: 64.
	truncElf unsignedShortAt: 61 put: 4.
	truncElf unsignedShortAt: 63 put: 3.
	self assert: (KaleidoscopeObjectCompiler detectObjectFormat: truncElf) equals: 'ELF64'.
	self assert: (KaleidoscopeObjectCompiler elf64SectionNamesIn: truncElf) equals: #(  ).
	self assert: (KaleidoscopeObjectCompiler objectSectionNames: truncElf) equals: #(  ).

	"Corrupt 208-byte ELF64 with 2 section headers: sh[0] has out-of-bounds sh_name=999999, sh[1] (.shstrtab) has invalid UTF-8 bytes"
	corruptUtf8Elf := ByteArray new: 208 withAll: 0.
	corruptUtf8Elf replaceFrom: 1 to: 6 with: #[ 16r7F 16r45 16r4C 16r46 2 1 ] startingAt: 1.
	corruptUtf8Elf unsignedLongLongAt: 41 put: 64. "e_shoff = 64"
	corruptUtf8Elf unsignedShortAt: 59 put: 64. "e_shentsize = 64"
	corruptUtf8Elf unsignedShortAt: 61 put: 2. "e_shnum = 2"
	corruptUtf8Elf unsignedShortAt: 63 put: 1. "e_shstrndx = 1"
	corruptUtf8Elf unsignedLongAt: 65 put: 999999. "sh[0].sh_name past strTabSize"
	corruptUtf8Elf unsignedLongAt: 129 put: 1. "sh[1].sh_name = 1 (points to invalid UTF-8)"
	corruptUtf8Elf unsignedLongLongAt: 128 + 25 put: 192. "sh[1].sh_offset = 192"
	corruptUtf8Elf unsignedLongLongAt: 128 + 33 put: 16. "sh[1].sh_size = 16"
	corruptUtf8Elf replaceFrom: 193 to: 198 with: #[ 0 16rFF 16rFE 16r80 16rC0 0 ] startingAt: 1.
	self assert: (KaleidoscopeObjectCompiler elf64SectionNamesIn: corruptUtf8Elf) equals: #(  ).
	self assert: (KaleidoscopeObjectCompiler objectSectionNames: corruptUtf8Elf) equals: #(  ).

	"2. Shell-injection triples, non-integer optLevel on compileIRWithLlc:, and guaranteed scratch temp-dir cleanup"
	{
		'; touch /tmp/kal_pwned #'.
		'-o/tmp/kal_pwned'.
		'x86_64$(id)'.
		'x86_64 `id`'.
		('x86_64' , (String with: Character null)) } do: [ :badTriple |
		self
			should: [
				(KaleidoscopeObjectCompiler new
					 source: 'def f(x) x + 1;';
					 target: badTriple;
					 yourself) compileToModule ]
			raise: KaleidoscopeCodegenError.
		self
			should: [
				KaleidoscopeObjectCompiler new
					compileIRWithLlc: 'define void @f() { ret void }'
					triple: badTriple
					optLevel: 2 ]
			raise: KaleidoscopeCodegenError ].

	self
		should: [
			KaleidoscopeObjectCompiler new
				compileIRWithLlc: 'define void @f() { ret void }'
				triple: 'x86_64-unknown-linux-gnu'
				optLevel: '2; touch /tmp/kal_pwned' ]
		raise: KaleidoscopeCodegenError.

	llcBin := KaleidoscopeObjectCompiler findLlcExecutable.
	llcBin ifNotNil: [
		| pidPrefix |
		pidPrefix := 'kal_llc_' , ([
			              (Smalltalk globals at: #LibC) uniqueInstance getpid asString , '_' ]
				              on: Error
				              do: [ '' ]).
		beforeTmpDirs := (FileLocator temp children
			                  select: [ :ref | ref basename beginsWith: pidPrefix ]
			                  thenCollect: #basename) asSet.
		self
			should: [
				KaleidoscopeObjectCompiler new
					compileIRWithLlc: 'define double @broken_syntax( {'
					triple: 'x86_64-unknown-linux-gnu'
					optLevel: 1 ]
			raise: KaleidoscopeCodegenError.
		self
			assert: ((FileLocator temp children
					  select: [ :ref | ref basename beginsWith: pidPrefix ]
					  thenCollect: #basename) asSet difference: beforeTmpDirs) isEmpty ].

	"3. Session customExternalSymbols propagate into KaleidoscopeObjectCompiler so custom 2-arg overrides keep (double, double) ABI"
	customSession := KaleidoscopeSession new backend: #interpreter; yourself.
	(customSession instVarNamed: 'customExternalSymbols')
		add: 'putchard';
		add: 'ldexp'.
	customSession evaluate: 'extern putchard(a b); extern ldexp(a b); def call_custom(x) putchard(x, 1) + ldexp(x, 2)'.
	customCompiler := KaleidoscopeObjectCompiler new
		                  session: customSession;
		                  source: '';
		                  optimizationLevel: 1;
		                  yourself.
	customIR := customCompiler compileToIR.
	self assert: (customIR includesSubstring: 'declare double @putchard(double, double)').
	self assert: (customIR includesSubstring: 'declare double @ldexp(double, double)').

	"4. Standalone Chapter 8 C ABI extern putchard(x) & printd(x) emit real external C declarations and link with C driver + single-quoted output path"
	standaloneCompiler := KaleidoscopeObjectCompiler new
		                      source:
			                      'def binary : 1 (a b) b;' , String lf
			                      , 'extern putchard(c);' , String lf
			                      , 'extern printd(x);' , String lf
			                      , 'def emit_banner(v) putchard(79) : putchard(75) : putchard(61) : printd(v);';
		                      optimizationLevel: 2;
		                      yourself.
	standaloneIR := standaloneCompiler compileToIR.
	self assert: (standaloneIR includesSubstring: 'declare double @putchard(double)').
	self assert: (standaloneIR includesSubstring: 'declare double @printd(double)').
	self deny: (standaloneIR includesSubstring: '@kal.rt.putchard').
	self deny: (standaloneIR includesSubstring: '@kal.rt.printd').
	self deny: (standaloneIR includesSubstring: '@__kal_ev_').
	self deny: (standaloneIR includesSubstring: '!llvmir.orc.extern_c').

	(KaleidoscopeSession isOrcExecutionAvailable or: [ llcBin notNil ]) ifTrue: [
		tmpDir := FileLocator temp / ('kal_ch8_io_' , UUID new asString36).
		tmpDir ensureCreateDirectory.
		[
			quotedObj := standaloneCompiler writeObjectFile:
				             tmpDir / 'sub ''quoted'' dir' / 'banner ''out''.o'.
			self assert: quotedObj exists.
			self assert: (quotedObj binaryReadStreamDo: [ :s | s contents ]) size > 64.

			ccBin := self findCCompilerOrNil.
			ccBin ifNotNil: [
				| driverFile binFile outFile rc |
				driverFile := tmpDir / 'io_driver.c'.
				binFile := tmpDir / 'io_driver_bin'.
				outFile := tmpDir / 'io_driver_out.txt'.
				driverFile writeStreamDo: [ :s |
					s
						nextPutAll: '#include <stdio.h>'; lf;
						nextPutAll: 'double putchard(double x) { fputc((char)x, stdout); return 0.0; }'; lf;
						nextPutAll: 'double printd(double x) { fprintf(stdout, "%.1f\n", x); return 0.0; }'; lf;
						nextPutAll: 'extern double emit_banner(double);'; lf;
						nextPutAll: 'int main(void) { emit_banner(42.5); return 0; }'; lf ].
				rc := self runShellCommand:
					      (self shellQuote: ccBin) , ' ' , (self shellQuote: driverFile fullName)
					      , ' ' , (self shellQuote: quotedObj fullName)
					      , ' -o ' , (self shellQuote: binFile fullName).
				rc ifNotNil: [
					self assert: rc equals: 0.
					rc := self runShellCommand:
						      (self shellQuote: binFile fullName) , ' > ' , (self shellQuote: outFile fullName).
					self assert: rc equals: 0.
					self assert: outFile contents trimBoth equals: 'OK=42.5' ] ] ]
			ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ] ]
]

{ #category : 'tests' }
KaleidoscopeObjectAndDwarfTest >> testObjectCompilerRunsOptPipelineBeforeLlcRejectsTopLevelCollisionProtectsDirectoriesAndHandlesLongDwarfLines [

	| varScript llcBin optBin objdumpCandidates objdumpBin caughtCollision wbCls emptyTempDir caughtDir longExpr longVarExpr interpLongRes longObjCompiler |
	"1. L-1: KaleidoscopeObjectCompiler runs opt -passes=default<O2> before llc when opt is available, promoting Chapter 7 allocas via SROA"
	varScript := 'def f(x) var a = x + 1, b = a * 2 in b;'.
	llcBin := KaleidoscopeObjectCompiler findLlcExecutable.
	optBin := (KaleidoscopeObjectCompiler respondsTo: #findOptExecutable)
		          ifTrue: [ KaleidoscopeObjectCompiler findOptExecutable ]
		          ifFalse: [ nil ].
	llcBin ifNotNil: [
		| aarchO0 aarchO2 wasmO2 x86IR x86LlcO2 prevOptEnv |
		aarchO0 := (KaleidoscopeObjectCompiler new
			            source: varScript;
			            target: #aarch64;
			            optimizationLevel: 0;
			            yourself) compileToObjectBytes.
		aarchO2 := (KaleidoscopeObjectCompiler new
			            source: varScript;
			            target: #aarch64;
			            optimizationLevel: 2;
			            yourself) compileToObjectBytes.
		wasmO2 := (KaleidoscopeObjectCompiler new
			           source: varScript;
			           target: #wasm64;
			           optimizationLevel: 2;
			           yourself) compileToObjectBytes.
		self assert: (KaleidoscopeObjectCompiler detectObjectFormat: wasmO2) equals: 'Wasm Object'.
		x86IR := (KaleidoscopeObjectCompiler new
			          source: varScript;
			          target: #x86_64;
			          optimizationLevel: 2;
			          yourself) compileToIR.
		x86LlcO2 := KaleidoscopeObjectCompiler new
			            compileIRWithLlc: x86IR
			            triple: 'x86_64-unknown-linux-gnu'
			            optLevel: 2.
		self assert: x86LlcO2 size > 64.

		optBin ifNotNil: [
			self assert: aarchO2 size < aarchO0 size.
			objdumpCandidates := OrderedCollection new.
			[ objdumpCandidates add: FileLocator home / '.local' / 'opt' / 'llvm' / 'bin' / 'llvm-objdump' ]
				on: Error
				do: [ :ignore | ].
			objdumpCandidates
				add: '/opt/homebrew/opt/llvm/bin/llvm-objdump' asFileReference;
				add: '/usr/local/opt/llvm/bin/llvm-objdump' asFileReference;
				add: '/usr/bin/llvm-objdump' asFileReference.
			objdumpBin := objdumpCandidates
				              detect: [ :ref | ref notNil and: [ ref exists ] ]
				              ifNone: [ nil ].
			objdumpBin ifNotNil: [
				| tmpDir o0File o2File x86File txt0 txt2 txtX86 rc |
				tmpDir := FileLocator temp / ('kal_l1_opt_' , UUID new asString36).
				tmpDir ensureCreateDirectory.
				[
					o0File := tmpDir / 'aarch_o0.o'.
					o2File := tmpDir / 'aarch_o2.o'.
					x86File := tmpDir / 'x86_o2.o'.
					txt0 := tmpDir / 'aarch_o0.txt'.
					txt2 := tmpDir / 'aarch_o2.txt'.
					txtX86 := tmpDir / 'x86_o2.txt'.
					o0File binaryWriteStreamDo: [ :s | s nextPutAll: aarchO0 ].
					o2File binaryWriteStreamDo: [ :s | s nextPutAll: aarchO2 ].
					x86File binaryWriteStreamDo: [ :s | s nextPutAll: x86LlcO2 ].
					rc := self runShellCommand:
						      (self shellQuote: objdumpBin fullName) , ' -d '
						      , (self shellQuote: o0File fullName) , ' > '
						      , (self shellQuote: txt0 fullName).
					self assert: rc equals: 0.
					rc := self runShellCommand:
						      (self shellQuote: objdumpBin fullName) , ' -d '
						      , (self shellQuote: o2File fullName) , ' > '
						      , (self shellQuote: txt2 fullName).
					self assert: rc equals: 0.
					rc := self runShellCommand:
						      (self shellQuote: objdumpBin fullName) , ' -d '
						      , (self shellQuote: x86File fullName) , ' > '
						      , (self shellQuote: txtX86 fullName).
					self assert: rc equals: 0.
					"Unoptimized -O0 spills allocas to [sp, ...], whereas -O2 with opt SROA has 0 stack spills"
					self assert: (txt0 contents includesSubstring: 'sp, #').
					self deny: (txt2 contents includesSubstring: 'sp, #').
					self deny: (txtX86 contents includesSubstring: '(%rsp)') ]
					ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ] ] ].

		"Graceful fallback to direct llc when OPT_BINARY is absent"
		prevOptEnv := [ OSEnvironment current at: 'OPT_BINARY' ifAbsent: [ nil ] ]
			              on: Error
			              do: [ nil ].
		[
			[ OSEnvironment current at: 'OPT_BINARY' put: '/nonexistent_opt_l1_fallback_probe' ]
				on: Error
				do: [ :ignore | ].
			self
				assert: (KaleidoscopeObjectCompiler new
						 compileIRWithLlc: x86IR
						 triple: 'x86_64-unknown-linux-gnu'
						 optLevel: 2) size > 64 ]
			ensure: [
				[
					prevOptEnv
						ifNil: [ OSEnvironment current removeKey: 'OPT_BINARY' ]
						ifNotNil: [ :v | OSEnvironment current at: 'OPT_BINARY' put: v ] ]
					on: Error
					do: [ :ignore | ] ] ].

	"2. L-3: Collision between topLevelSymbolName and defined/extern function raises KaleidoscopeCodegenError, and Workbench reports OBJECT ERROR"
	caughtCollision := nil.
	[ (KaleidoscopeObjectCompiler new source: 'def main_expr(x) x; 1;') compileToModule ]
		on: KaleidoscopeCodegenError
		do: [ :ex | caughtCollision := ex ].
	self assert: caughtCollision notNil.
	self assert: (caughtCollision messageText includesSubstring: 'Top-level expression entry symbol').
	self assert: (caughtCollision messageText includesSubstring: 'collides').
	self assert: (caughtCollision messageText includesSubstring: 'main_expr').

	caughtCollision := nil.
	[
		(KaleidoscopeObjectCompiler new
			 source: 'def foo(x) x; 1;';
			 topLevelSymbolName: 'foo';
			 yourself) compileToObjectBytes ]
		on: KaleidoscopeCodegenError
		do: [ :ex | caughtCollision := ex ].
	self assert: caughtCollision notNil.
	self assert: (caughtCollision messageText includesSubstring: 'foo').

	self
		should: [ (KaleidoscopeObjectCompiler new source: 'extern main_expr(x); 1;') compileToModule ]
		raise: KaleidoscopeCodegenError.

	"Defining main_expr(x) with NO top-level anonymous expression has no collision and succeeds"
	self assert: (((KaleidoscopeObjectCompiler new source: 'def main_expr(x) x + 1;') compileToIR)
			 includesSubstring: 'define double @main_expr(double %x)').

	wbCls := Smalltalk globals at: #KaleidoscopeWorkbenchPresenter ifAbsent: [ nil ].
	wbCls ifNotNil: [
		| wb |
		wb := wbCls new.
		[
			wb sourceEditor text: 'def ok_before_collision(x) x + 1;'.
			wb compileCurrentObject.
			self assert: (wb objectSummaryPresenter text asString includesSubstring: '@ok_before_collision').

			wb sourceEditor text: 'def main_expr(x) x; 1;'.
			wb compileCurrentObject.
			self assert: (wb consoleText text asString beginsWith: 'OBJECT ERROR [KaleidoscopeCodegenError]:').
			self deny: (wb objectSummaryPresenter text asString includesSubstring: 'Offline Target IR').
			self deny: (wb objectSummaryPresenter text asString includesSubstring: '@ok_before_collision').
			self assert: (wb objectSummaryPresenter text asString includesSubstring: 'OBJECT ERROR [KaleidoscopeCodegenError]:') ]
			ensure: [ [ wb session dispose ] on: Error do: [ :ignore | ] ] ].

	"3. L-4: writeObjectFile: on an existing empty directory raises KaleidoscopeCodegenError and leaves directory intact"
	emptyTempDir := FileLocator temp / ('kal_l4_emptydir_' , UUID new asString36).
	emptyTempDir ensureCreateDirectory.
	[
		caughtDir := nil.
		[
			(KaleidoscopeObjectCompiler new source: 'def f(x) x + 1;')
				writeObjectFile: emptyTempDir ]
			on: KaleidoscopeCodegenError
			do: [ :ex | caughtDir := ex ].
		self assert: caughtDir notNil.
		self assert: (caughtDir messageText includesSubstring: 'Cannot write object file over an existing directory').
		self assert: emptyTempDir exists.
		self assert: emptyTempDir isDirectory ]
		ensure: [ [ emptyTempDir ensureDeleteAll ] on: Error do: [ :ignore | ] ].

	"4. L-2 end-to-end: 70,000-character single-line expression with debugInfo: true succeeds on #interpreter, #orc, and KaleidoscopeObjectCompiler"
	longExpr := (String new: 69995 withAll: Character space) , '40 + 2'.
	longVarExpr := (String new: 69995 withAll: Character space) , 'var a = 40 in a + 2'.
	interpLongRes := (KaleidoscopeSession new
		                  backend: #interpreter;
		                  debugInfo: true;
		                  yourself) evaluate: longExpr.
	self assert: interpLongRes value equals: 42.0.
	self assert: (interpLongRes irString includesSubstring: '!DILocation(line: 1, column: 0,').

	KaleidoscopeSession isOrcExecutionAvailable ifTrue: [
		| orcSession |
		orcSession := KaleidoscopeSession new
			              backend: #orc;
			              optimizationLevel: 2;
			              debugInfo: true;
			              yourself.
		[
			self assert: (orcSession evaluate: longExpr) value equals: 42.0.
			self assert: (orcSession evaluate: longVarExpr) value equals: 42.0 ]
			ensure: [ orcSession dispose ] ].

	longObjCompiler := KaleidoscopeObjectCompiler new
		                   source: longVarExpr;
		                   optimizationLevel: 2;
		                   debugInfo: true;
		                   yourself.
	self assert: (longObjCompiler compileToIR includesSubstring: '!DILocation(line: 1, column: 0,').
	(KaleidoscopeSession isOrcExecutionAvailable or: [ llcBin notNil ]) ifTrue: [
		| longObjBytes |
		longObjBytes := longObjCompiler compileToObjectBytes.
		self assert: longObjBytes size > 64.
		self assert: (KaleidoscopeObjectCompiler objectHasDwarfDebugSections: longObjBytes) ]
]

