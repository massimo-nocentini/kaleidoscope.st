Class {
	#name : 'KaleidoscopeMockLegacyOrcEngine',
	#superclass : 'Object',
	#instVars : [
		'available',
		'enabled',
		'invokeSupported',
		'orcDisabled'
	],
	#category : 'Kaleidoscope-Tests',
	#package : 'Kaleidoscope-Tests'
}

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> available: aBoolean [

	available := aBoolean
]

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> enabled: aBoolean [

	enabled := aBoolean
]

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> orcDisabled: aBoolean [

	orcDisabled := aBoolean
]

{ #category : 'compiling' }
KaleidoscopeMockLegacyOrcEngine >> compilePrimitiveIR: irString symbol: symString name: unitName optLevel: optInt [

	^ #mockLegacyUnit
]

{ #category : 'controlling' }
KaleidoscopeMockLegacyOrcEngine >> enable [

	enabled := true
]

{ #category : 'initialization' }
KaleidoscopeMockLegacyOrcEngine >> initialize [

	super initialize.
	available := true.
	enabled := true.
	invokeSupported := false
]

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> invokePrimitiveUnit: unit with: arg1 [

	LLVMOrcError signal: 'primitiveInvokePrimitiveUnit failed (#''not found'')'
]

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> invokePrimitiveUnit: unit with: arg1 with: arg2 [

	LLVMOrcError signal: 'primitiveInvokePrimitiveUnit failed (#''not found'')'
]

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> invokePrimitiveUnit: unit with: arg1 with: arg2 with: arg3 [

	LLVMOrcError signal: 'primitiveInvokePrimitiveUnit failed (#''not found'')'
]

{ #category : 'accessing' }
KaleidoscopeMockLegacyOrcEngine >> invokeSupported: aBoolean [

	invokeSupported := aBoolean
]

{ #category : 'testing' }
KaleidoscopeMockLegacyOrcEngine >> isAvailable [

	^ available
]

{ #category : 'testing' }
KaleidoscopeMockLegacyOrcEngine >> isEnabled [

	^ enabled
]

{ #category : 'testing' }
KaleidoscopeMockLegacyOrcEngine >> isInvokePrimitiveUnitSupported [

	^ invokeSupported
]

{ #category : 'testing' }
KaleidoscopeMockLegacyOrcEngine >> isOrcDisabledByEnvironment [

	^ orcDisabled == true
]

{ #category : 'compiling' }
KaleidoscopeMockLegacyOrcEngine >> retireCodeUnit: unit [

	^ self
]
