"
I compile Kaleidoscope source or session definitions into standalone Chapter 8 relocatable object files (`.o` — ELF64, Mach-O 64, or WebAssembly object format) with unmangled exported C ABI linkage (`define double @average(...) nounwind ""no-builtins""`).

On Hybrid VMs with `LLVMOrcPlugin`, host object code is emitted directly in-process via `LLVMOrcEngine >> #compileObjectIR:triple:optLevel:` with zero subprocess overhead. For cross-compilation targets (`#aarch64`, `#'arm64-apple-darwin'`, `#wasm64`) or on Stock non-ORC VMs, I fall back automatically and safely (zero shell injection) to `llc -filetype=obj` when available.
"
Class {
	#name : 'KaleidoscopeObjectCompiler',
	#superclass : 'Object',
	#instVars : [
		'source',
		'session',
		'engine',
		'target',
		'optimizationLevel',
		'topLevelSymbolName',
		'debugInfo',
		'sourceFilename',
		'sourceDirectory'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'target layout' }
KaleidoscopeObjectCompiler class >> defaultDataLayoutForTriple: aTripleString [

	| lower |
	lower := (aTripleString ifNil: [ '' ]) asString asLowercase.
	(lower includesSubstring: 'wasm') ifTrue: [
		^ (LLVMTargetLayout defaultWasm64EmscriptenAddress32: false) targetDataLayout ].
	((lower beginsWith: 'aarch64') or: [ lower beginsWith: 'arm64' ]) ifTrue: [
		((lower includesSubstring: 'apple')
			 or: [ (lower includesSubstring: 'darwin') or: [ lower includesSubstring: 'macos' ] ])
			ifTrue: [ ^ LLVMTargetLayout defaultNativeAArch64DarwinNoJIT targetDataLayout ].
		^ LLVMTargetLayout defaultNativeAArch64LinuxNoJIT targetDataLayout ].
	((lower includesSubstring: 'apple')
		 or: [ (lower includesSubstring: 'darwin') or: [ lower includesSubstring: 'macos' ] ])
		ifTrue: [ ^ LLVMTargetLayout defaultNativeX86_64DarwinNoJIT targetDataLayout ].
	^ LLVMTargetLayout defaultNativeX86_64LinuxNoJIT targetDataLayout
]

{ #category : 'target layout' }
KaleidoscopeObjectCompiler class >> detectObjectFormat: aByteArray [

	| magic4 |
	((aByteArray isKindOf: ByteArray) and: [ aByteArray size >= 4 ]) ifFalse: [
		^ 'Unknown' ].
	magic4 := aByteArray copyFrom: 1 to: 4.
	magic4 = #[ 16r7F 16r45 16r4C 16r46 ] ifTrue: [
		^ (aByteArray size >= 5 and: [ (aByteArray at: 5) = 2 ])
			  ifTrue: [ 'ELF64' ]
			  ifFalse: [ 'ELF32' ] ].
	(magic4 = #[ 16rCF 16rFA 16rED 16rFE ] or: [
		 magic4 = #[ 16rFE 16rED 16rFA 16rCF ] ]) ifTrue: [ ^ 'Mach-O 64' ].
	magic4 = #[ 0 97 115 109 ] ifTrue: [ ^ 'Wasm Object' ].
	^ 'Unknown'
]

{ #category : 'inspection' }
KaleidoscopeObjectCompiler class >> elf64SectionNamesIn: aByteArray [

	| shoff shentsize shnum shstrndx strHdrOff strTabOff strTabSize names |
	((aByteArray isKindOf: ByteArray) and: [
		 aByteArray size >= 64 and: [
			 (aByteArray copyFrom: 1 to: 6) = #[ 16r7F 16r45 16r4C 16r46 2 1 ] ] ])
		ifFalse: [ ^ #(  ) ].
	shoff := aByteArray unsignedLongLongAt: 41.
	shentsize := aByteArray unsignedShortAt: 59.
	shnum := aByteArray unsignedShortAt: 61.
	shstrndx := aByteArray unsignedShortAt: 63.
	(shoff > 0 and: [
		 shentsize >= 64 and: [
			 shnum > 0 and: [
				 shstrndx < shnum and: [
					 shoff + (shnum * shentsize) <= aByteArray size ] ] ] ])
		ifFalse: [ ^ #(  ) ].
	strHdrOff := shoff + (shstrndx * shentsize).
	strTabOff := aByteArray unsignedLongLongAt: strHdrOff + 25.
	strTabSize := aByteArray unsignedLongLongAt: strHdrOff + 33.
	strTabOff + strTabSize <= aByteArray size ifFalse: [ ^ #(  ) ].
	names := OrderedCollection new: shnum.
	0 to: shnum - 1 do: [ :idx |
		| hdrOff nameOff pos endPos |
		hdrOff := shoff + (idx * shentsize).
		nameOff := aByteArray unsignedLongAt: hdrOff + 1.
		nameOff < strTabSize ifTrue: [
			pos := strTabOff + nameOff + 1.
			endPos := pos.
			[ endPos <= (strTabOff + strTabSize) and: [ (aByteArray at: endPos) ~= 0 ] ]
				whileTrue: [ endPos := endPos + 1 ].
			endPos > pos ifTrue: [
				| decoded |
				decoded := [ (aByteArray copyFrom: pos to: endPos - 1) utf8Decoded ]
					           on: Error
					           do: [ nil ].
				decoded ifNotNil: [ names add: decoded ] ] ] ].
	^ names asArray
]

{ #category : 'inspection' }
KaleidoscopeObjectCompiler class >> objectSectionNames: aByteArray [

	| fmt ascii found |
	fmt := self detectObjectFormat: aByteArray.
	fmt = 'ELF64' ifTrue: [
		| elfNames |
		elfNames := self elf64SectionNamesIn: aByteArray.
		elfNames isNotEmpty ifTrue: [ ^ elfNames ] ].
	(aByteArray isKindOf: ByteArray) ifFalse: [ ^ #(  ) ].
	ascii := String new: aByteArray size streamContents: [ :s |
		         aByteArray do: [ :b |
			         s nextPut: ((b between: 32 and: 126)
					          ifTrue: [ Character value: b ]
					          ifFalse: [ $. ]) ] ].
	found := OrderedCollection new.
	#( '__text' '__debug_info' '__debug_line' '__debug_abbrev' '__debug_str'
	   '.text' '.debug_info' '.debug_line' '.debug_abbrev' '.debug_str' 'linking' )
		do: [ :candidate |
			(ascii includesSubstring: candidate) ifTrue: [ found add: candidate ] ].
	^ found asArray
]

{ #category : 'inspection' }
KaleidoscopeObjectCompiler class >> objectHasDwarfDebugSections: aByteArray [

	| sections |
	sections := self objectSectionNames: aByteArray.
	^ (sections anySatisfy: [ :n |
		   (n includesSubstring: 'debug_info') ]) and: [
		  sections anySatisfy: [ :n |
			  n includesSubstring: 'debug_line' ] ]
]

{ #category : 'target layout' }
KaleidoscopeObjectCompiler class >> detectOfflineHostTriple [

	| platform osName isDarwin isArm |
	platform := OSPlatform current.
	osName := [ platform platformName asLowercase ]
		          on: Error
		          do: [ 'unix' ].
	isDarwin := (osName includesSubstring: 'mac') or: [ osName includesSubstring: 'darwin' ].
	isArm := [
		         | arch |
		         arch := (platform respondsTo: #architectureName)
			                 ifTrue: [ platform architectureName asLowercase ]
			                 ifFalse: [ '' ].
		         (arch includesSubstring: 'arm') or: [ arch includesSubstring: 'aarch64' ] ]
		         on: Error
		         do: [ false ].
	isDarwin ifTrue: [
		^ isArm
			  ifTrue: [ 'arm64-apple-macos11.0' ]
			  ifFalse: [ 'x86_64-apple-macos11.0' ] ].
	^ isArm
		  ifTrue: [ 'aarch64-unknown-linux-gnu' ]
		  ifFalse: [ 'x86_64-unknown-linux-gnu' ]
]

{ #category : 'tools' }
KaleidoscopeObjectCompiler class >> findLlcExecutable [

	^ self
		  findLlvmToolNamed: 'llc'
		  envVar: 'LLC_BINARY'
]

{ #category : 'tools' }
KaleidoscopeObjectCompiler class >> findOptExecutable [

	^ self findOptExecutableForLlc: self findLlcExecutable
]

{ #category : 'tools' }
KaleidoscopeObjectCompiler class >> findOptExecutableForLlc: anLlcPathOrNil [

	| envPath envRef sibling |
	envPath := [ (OSEnvironment current at: 'OPT_BINARY' ifAbsent: [ '' ]) asString trimBoth ]
		           on: Error
		           do: [ '' ].
	envPath isNotEmpty ifTrue: [
		envRef := envPath asFileReference.
		^ (envRef exists and: [ envRef isDirectory not ])
			  ifTrue: [ envRef fullName ]
			  ifFalse: [ nil ] ].
	(anLlcPathOrNil notNil and: [ anLlcPathOrNil isNotEmpty ]) ifTrue: [
		sibling := [ anLlcPathOrNil asFileReference parent / 'opt' ]
			           on: Error
			           do: [ nil ].
		(sibling notNil and: [ sibling exists and: [ sibling isDirectory not ] ])
			ifTrue: [ ^ sibling fullName ] ].
	^ self
		  findLlvmToolNamed: 'opt'
		  envVar: 'OPT_BINARY'
]

{ #category : 'tools' }
KaleidoscopeObjectCompiler class >> findLlvmDwarfdumpExecutable [

	^ self
		  findLlvmToolNamed: 'llvm-dwarfdump'
		  envVar: 'LLVM_DWARFDUMP_BINARY'
]

{ #category : 'tools' }
KaleidoscopeObjectCompiler class >> findLlvmToolNamed: aToolName envVar: anEnvVarName [

	| envPath envRef candidates |
	envPath := [ (OSEnvironment current at: anEnvVarName ifAbsent: [ '' ]) asString trimBoth ]
		           on: Error
		           do: [ '' ].
	envPath isNotEmpty ifTrue: [
		envRef := envPath asFileReference.
		^ (envRef exists and: [ envRef isDirectory not ])
			  ifTrue: [ envRef fullName ]
			  ifFalse: [ nil ] ].
	candidates := OrderedCollection new.
	[ candidates add: FileLocator home / '.local' / 'opt' / 'llvm' / 'bin' / aToolName ]
		on: Error
		do: [ :ignore | ].
	candidates
		add: ('/opt/homebrew/opt/llvm/bin/' , aToolName) asFileReference;
		add: ('/usr/local/opt/llvm/bin/' , aToolName) asFileReference;
		add: ('/usr/bin/' , aToolName) asFileReference.
	candidates do: [ :ref |
		(ref notNil and: [ ref exists and: [ ref isDirectory not ] ]) ifTrue: [
			^ ref fullName ] ].
	^ nil
]

{ #category : 'target layout' }
KaleidoscopeObjectCompiler class >> isValidTripleString: aString [

	| bytes first |
	(aString isString and: [ aString isNotEmpty and: [ aString size <= 128 ] ])
		ifFalse: [ ^ false ].
	bytes := aString utf8Encoded.
	first := bytes first.
	((first between: 65 and: 90)
		 or: [ (first between: 97 and: 122) or: [ first between: 48 and: 57 ] ])
		ifFalse: [ ^ false ].
	^ bytes allSatisfy: [ :b |
		  (b between: 65 and: 90)
			  or: [ (b between: 97 and: 122)
			  or: [ (b between: 48 and: 57)
			  or: [ b = 45 or: [ b = 95 or: [ b = 46 ] ] ] ] ] ]
]

{ #category : 'target layout' }
KaleidoscopeObjectCompiler class >> layoutAndTripleForTarget: aTargetSymbolOrString engine: anOrcEngineOrNil [

	| key hostTriple dl |
	(aTargetSymbolOrString isNil or: [
		 aTargetSymbolOrString = '' or: [ aTargetSymbolOrString asSymbol == #host ] ])
		ifTrue: [
			hostTriple := nil.
			dl := nil.
			(anOrcEngineOrNil notNil and: [ anOrcEngineOrNil isAvailable ]) ifTrue: [
				hostTriple := [ (anOrcEngineOrNil info at: #hostTriple) asString ]
					              on: Error
					              do: [ nil ].
				dl := [ anOrcEngineOrNil vmLayout targetDataLayout ]
					      on: Error
					      do: [ nil ] ].
			(hostTriple isNil or: [ hostTriple isEmpty ]) ifTrue: [
				hostTriple := self detectOfflineHostTriple ].
			(dl isNil or: [ dl isEmpty ]) ifTrue: [
				dl := self defaultDataLayoutForTriple: hostTriple ].
			^ { hostTriple. dl } ].

	key := aTargetSymbolOrString asString.
	(key = 'x86_64' or: [ key = 'x86_64-linux' or: [ key = 'x86_64-unknown-linux-gnu' ] ])
		ifTrue: [
			^ {
				  'x86_64-unknown-linux-gnu'.
				  LLVMTargetLayout defaultNativeX86_64LinuxNoJIT targetDataLayout } ].
	(key = 'x86_64-apple-darwin' or: [ key = 'x86_64-apple-macos11.0' ]) ifTrue: [
		^ {
			  'x86_64-apple-macos11.0'.
			  LLVMTargetLayout defaultNativeX86_64DarwinNoJIT targetDataLayout } ].
	(key = 'aarch64' or: [ key = 'aarch64-linux' or: [ key = 'aarch64-unknown-linux-gnu' ] ])
		ifTrue: [
			^ {
				  'aarch64-unknown-linux-gnu'.
				  LLVMTargetLayout defaultNativeAArch64LinuxNoJIT targetDataLayout } ].
	(key = 'arm64-apple-darwin' or: [ key = 'aarch64-apple-darwin' ]) ifTrue: [
		^ {
			  'arm64-apple-darwin'.
			  LLVMTargetLayout defaultNativeAArch64DarwinNoJIT targetDataLayout } ].
	(key = 'arm64-apple-macos11.0' or: [ key = 'aarch64-apple-macos11.0' ]) ifTrue: [
		^ {
			  'arm64-apple-macos11.0'.
			  LLVMTargetLayout defaultNativeAArch64DarwinNoJIT targetDataLayout } ].
	(key = 'wasm64' or: [ key = 'wasm64-unknown-unknown' ]) ifTrue: [
		^ {
			  'wasm64-unknown-unknown'.
			  (LLVMTargetLayout defaultWasm64EmscriptenAddress32: false) targetDataLayout } ].
	key = 'wasm64-unknown-emscripten' ifTrue: [
		^ {
			  'wasm64-unknown-emscripten'.
			  (LLVMTargetLayout defaultWasm64EmscriptenAddress32: false) targetDataLayout } ].

	(self isValidTripleString: key) ifFalse: [
		KaleidoscopeCodegenError
			signal: 'Invalid target triple: ' , key printString
			at: nil ].
	^ { key. (self defaultDataLayoutForTriple: key) }
]

{ #category : 'tools' }
KaleidoscopeObjectCompiler class >> shellQuote: aPathString [

	| s |
	s := aPathString asString.
	(s includes: Character null) ifTrue: [
		KaleidoscopeCodegenError
			signal: 'File path must not contain NUL bytes'
			at: nil ].
	^ '''' , (s copyReplaceAll: '''' with: '''\''''') , ''''
]

{ #category : 'target layout' }
KaleidoscopeObjectCompiler class >> supportedTargets [

	^ #( #host #x86_64 #aarch64 #'arm64-apple-darwin' #wasm64 )
]

{ #category : 'compiling' }
KaleidoscopeObjectCompiler >> compileIRWithLlc: anIRString triple: aTripleString optLevel: anOptInt [

	| llcPath optPath libC pidTag tmpDir llFile llcInputFile optFile optErrFile objFile errFile optCmd optRc cmd rc errMsg |
	(self class isValidTripleString: aTripleString) ifFalse: [
		KaleidoscopeCodegenError
			signal: 'Invalid target triple for llc: ' , aTripleString printString
			at: nil ].
	(anOptInt isInteger and: [ anOptInt between: 0 and: 3 ]) ifFalse: [
		KaleidoscopeCodegenError
			signal: 'Invalid optimization level for llc: ' , anOptInt printString
			at: nil ].
	llcPath := self class findLlcExecutable.
	llcPath ifNil: [
		KaleidoscopeTargetUnavailableError
			signal: 'Target ''' , aTripleString
				, ''' is not registered in host LLVMOrcPlugin and external llc was not found'
			at: nil ].
	libC := Smalltalk globals at: #LibC ifAbsent: [
		        KaleidoscopeTargetUnavailableError
			        signal: 'LibC is unavailable to invoke external llc'
			        at: nil ].
	optPath := anOptInt > 0
		           ifTrue: [ self class findOptExecutableForLlc: llcPath ]
		           ifFalse: [ nil ].
	pidTag := [ libC uniqueInstance getpid asString , '_' ]
		          on: Error
		          do: [ '' ].
	tmpDir := FileLocator temp / ('kal_llc_' , pidTag , UUID new asString36).
	tmpDir ensureCreateDirectory.
	^ [
		  llFile := tmpDir / 'module.ll'.
		  llcInputFile := llFile.
		  objFile := tmpDir / 'module.o'.
		  errFile := tmpDir / 'llc_err.txt'.
		  llFile writeStreamDo: [ :s | s nextPutAll: anIRString ].
		  optPath ifNotNil: [
			  optFile := tmpDir / 'module.opt.ll'.
			  optErrFile := tmpDir / 'opt_err.txt'.
			  optCmd := (self class shellQuote: optPath)
			            , ' -S -passes=' , (self class shellQuote: 'default<O' , anOptInt asString , '>')
			            , ' -mtriple=' , (self class shellQuote: aTripleString)
			            , ' ' , (self class shellQuote: llFile fullName)
			            , ' -o ' , (self class shellQuote: optFile fullName)
			            , ' 2>' , (self class shellQuote: optErrFile fullName).
			  optRc := libC uniqueInstance system: optCmd.
			  (optRc = 0 and: [ optFile exists ]) ifTrue: [
				  llcInputFile := optFile ] ].
		  cmd := (self class shellQuote: llcPath)
		         , ' -filetype=obj -relocation-model=pic -O' , anOptInt asString
		         , ' -mtriple=' , (self class shellQuote: aTripleString)
		         , ' ' , (self class shellQuote: llcInputFile fullName)
		         , ' -o ' , (self class shellQuote: objFile fullName)
		         , ' 2>' , (self class shellQuote: errFile fullName).
		  rc := libC uniqueInstance system: cmd.
		  (rc = 0 and: [ objFile exists ]) ifFalse: [
			  errMsg := errFile exists
				            ifTrue: [ errFile contents trimBoth ]
				            ifFalse: [ 'exit status ' , rc printString ].
			  (errMsg asLowercase includesSubstring: 'unable to get target for')
				  ifTrue: [
					  KaleidoscopeTargetUnavailableError
						  signal: 'llc target unavailable for ''' , aTripleString , ''': ' , errMsg
						  at: nil ].
			  KaleidoscopeCodegenError
				  signal: 'llc object compilation failed for ''' , aTripleString , ''': ' , errMsg
				  at: nil ].
		  objFile binaryReadStreamDo: [ :s | s contents ] ]
		  ensure: [ [ tmpDir ensureDeleteAll ] on: Error do: [ :ignore | ] ]
]

{ #category : 'compiling' }
KaleidoscopeObjectCompiler >> compileToIR [

	^ self compileToModule printIR
]

{ #category : 'compiling' }
KaleidoscopeObjectCompiler >> compileToModule [

	| parser defs exts customSyms nodes pair cg mod |
	parser := KaleidoscopeParser new.
	defs := Dictionary new.
	exts := Dictionary new.
	customSyms := #(  ).
	session ifNotNil: [ :s |
		parser binaryPrecedence: s binaryPrecedence.
		defs := s definitions.
		exts := s externals.
		customSyms := s customExternalSymbols ].
	nodes := (source notNil and: [ source isNotEmpty ])
		         ifTrue: [ parser parseScript: source ]
		         ifFalse: [ #(  ) ].
	pair := self class
		        layoutAndTripleForTarget: target
		        engine: self engine.
	cg := KaleidoscopeCodegen new
		      definitions: defs;
		      externals: exts;
		      customExternalSymbols: customSyms;
		      exportCABI: true;
		      topLevelSymbolName: self topLevelSymbolName;
		      enableRuntimeGuards: false;
		      captureStandardIO: false;
		      yourself.
	(cg respondsTo: #debugInfo:) ifTrue: [
		cg
			debugInfo: self effectiveDebugInfo;
			sourceFilename: self effectiveSourceFilename;
			sourceDirectory: self effectiveSourceDirectory;
			isOptimized: self optimizationLevel > 0 ].
	mod := cg emitModuleForNodes: nodes.
	mod
		targetTriple: pair first;
		targetDataLayout: pair second.
	^ mod
]

{ #category : 'compiling' }
KaleidoscopeObjectCompiler >> compileModuleToObjectBytes: anLLVMModule [

	| ir triple orcTriple eng |
	ir := anLLVMModule printIR.
	triple := anLLVMModule targetTriple.
	orcTriple := self isHostTarget
		             ifTrue: [ nil ]
		             ifFalse: [ triple ].
	eng := self engine.
	(eng notNil and: [
		 eng isAvailable and: [
			 ((eng respondsTo: #isOrcDisabledByEnvironment) not or: [
				  eng isOrcDisabledByEnvironment not ]) and: [
				 (eng respondsTo: #isCompileObjectSupported) and: [
					 eng isCompileObjectSupported ] ] ] ]) ifTrue: [
		eng isEnabled ifFalse: [ eng enable ].
		[
			^ eng
				  compileObjectIR: ir
				  triple: orcTriple
				  optLevel: self optimizationLevel ]
			on: LLVMOrcError
			do: [ :ex |
				ex errorCode == #'unsupported operation' ifFalse: [ ex pass ] ] ].
	^ self
		  compileIRWithLlc: ir
		  triple: triple
		  optLevel: self optimizationLevel
]

{ #category : 'compiling' }
KaleidoscopeObjectCompiler >> compileToObjectBytes [

	^ self compileModuleToObjectBytes: self compileToModule
]

{ #category : 'private' }
KaleidoscopeObjectCompiler >> isHostTarget [

	^ target isNil or: [ target = '' or: [ target asSymbol == #host ] ]
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> debugInfo [

	^ debugInfo
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> debugInfo: aBooleanOrNil [

	debugInfo := aBooleanOrNil ifNotNil: [ aBooleanOrNil == true ]
]

{ #category : 'private' }
KaleidoscopeObjectCompiler >> effectiveDebugInfo [

	debugInfo ifNotNil: [ ^ debugInfo == true ].
	(session notNil and: [ session respondsTo: #debugInfo ]) ifTrue: [
		^ session debugInfo ].
	^ false
]

{ #category : 'private' }
KaleidoscopeObjectCompiler >> effectiveSourceDirectory [

	(sourceDirectory notNil and: [ sourceDirectory isNotEmpty ]) ifTrue: [
		^ sourceDirectory ].
	(session notNil and: [ session respondsTo: #sourceDirectory ]) ifTrue: [
		^ session sourceDirectory ].
	^ '.'
]

{ #category : 'private' }
KaleidoscopeObjectCompiler >> effectiveSourceFilename [

	(sourceFilename notNil and: [ sourceFilename isNotEmpty ]) ifTrue: [
		^ sourceFilename ].
	(session notNil and: [ session respondsTo: #sourceFilename ]) ifTrue: [
		^ session sourceFilename ].
	^ 'kaleidoscope.ks'
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> engine [

	engine ifNotNil: [ ^ engine ].
	session ifNotNil: [ ^ session engine ].
	^ engine := LLVMOrcEngine default
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> engine: anOrcEngine [

	engine := anOrcEngine
]

{ #category : 'initialization' }
KaleidoscopeObjectCompiler >> initialize [

	super initialize.
	source := ''.
	target := #host.
	optimizationLevel := nil.
	topLevelSymbolName := 'main_expr'.
	debugInfo := nil.
	sourceFilename := nil.
	sourceDirectory := nil
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> optimizationLevel [

	optimizationLevel ifNotNil: [ ^ optimizationLevel ].
	session ifNotNil: [ ^ session optimizationLevel ].
	^ 2
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> optimizationLevel: anInteger [

	(anInteger isInteger and: [ anInteger between: 0 and: 3 ]) ifFalse: [
		self error: 'optimizationLevel must be an integer in 0..3' ].
	optimizationLevel := anInteger
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> session [

	^ session
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> session: aKaleidoscopeSession [

	session := aKaleidoscopeSession
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> source [

	^ source
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> source: aSourceString [

	source := (aSourceString ifNil: [ '' ]) asString
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> sourceDirectory [

	^ sourceDirectory
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> sourceDirectory: aDirectoryString [

	sourceDirectory := aDirectoryString asString
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> sourceFilename [

	^ sourceFilename
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> sourceFilename: aFilenameString [

	sourceFilename := aFilenameString asString
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> target [

	^ target ifNil: [ #host ]
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> target: aTargetSymbolOrTripleString [

	target := aTargetSymbolOrTripleString
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> topLevelSymbolName [

	^ topLevelSymbolName ifNil: [ 'main_expr' ]
]

{ #category : 'accessing' }
KaleidoscopeObjectCompiler >> topLevelSymbolName: aSymbolNameString [

	topLevelSymbolName := aSymbolNameString asString
]

{ #category : 'compiling' }
KaleidoscopeObjectCompiler >> writeObjectFile: aPathOrFileReference [

	| ref bytes |
	(aPathOrFileReference isNil or: [
		 aPathOrFileReference isString and: [ aPathOrFileReference isEmpty ] ])
		ifTrue: [
			KaleidoscopeCodegenError
				signal: 'Object output file path must be non-empty'
				at: nil ].
	ref := aPathOrFileReference asFileReference.
	(ref exists and: [ ref isDirectory ]) ifTrue: [
		KaleidoscopeCodegenError
			signal: 'Cannot write object file over an existing directory: ' , ref fullName
			at: nil ].
	bytes := self compileToObjectBytes.
	(ref exists and: [ ref isDirectory ]) ifTrue: [
		KaleidoscopeCodegenError
			signal: 'Cannot write object file over an existing directory: ' , ref fullName
			at: nil ].
	ref parent ensureCreateDirectory.
	ref exists ifTrue: [ ref delete ].
	ref binaryWriteStreamDo: [ :s | s nextPutAll: bytes ].
	^ ref
]
