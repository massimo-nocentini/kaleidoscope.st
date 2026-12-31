"
I evaluate Kaleidoscope AST expressions in pure Smalltalk with IEEE-754 floating-point semantics matching LLVM IR (`fcmp ult`, `fcmp one`, non-trapping division, and `<cmath>` external functions), providing automatic fallback on stock Pharo 12–15 and WebAssembly VMs without `LLVMOrcPlugin`.
"
Class {
	#name : 'KaleidoscopeInterpreter',
	#superclass : 'Object',
	#instVars : [
		'definitions',
		'externals',
		'customExternalSymbols',
		'environment',
		'outputBuffer',
		'maxCallDepth',
		'maxLoopSteps',
		'maxTileSteps',
		'currentCallDepth',
		'currentLoopSteps',
		'currentTileSteps'
	],
	#classVars : [
		'BinaryMathTable',
		'HalfPiScaled1344',
		'Ln2Scaled136',
		'UnaryMathTable'
	],
	#category : 'Kaleidoscope-Core',
	#package : 'Kaleidoscope-Core'
}

{ #category : 'class initialization' }
KaleidoscopeInterpreter class >> initialize [

	self resetMathTables
]

{ #category : 'class initialization' }
KaleidoscopeInterpreter class >> resetMathTables [

	UnaryMathTable := nil.
	BinaryMathTable := nil.
	Ln2Scaled136 := nil.
	HalfPiScaled1344 := nil
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> negativeZero [

	^ -1.0 * 0.0
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> withSignOf: signFloat magnitude: magFloat [

	^ ((signFloat at: 1) bitShift: -31) = 1
		  ifTrue: [ magFloat = 0.0 ifTrue: [ self negativeZero ] ifFalse: [ 0.0 - magFloat ] ]
		  ifFalse: [ magFloat = 0.0 ifTrue: [ 0.0 ] ifFalse: [ magFloat ] ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> fixed136AtanhSeriesForFraction: uFrac [

	| scale uScaled u2Scaled term sum k contrib |
	scale := 1 bitShift: 136.
	uScaled := (uFrac numerator * scale) quo: uFrac denominator.
	u2Scaled := (uScaled * uScaled) quo: scale.
	term := uScaled.
	sum := uScaled.
	k := 0.
	[
		k := k + 1.
		term := (term * u2Scaled) quo: scale.
		contrib := term quo: 2 * k + 1.
		contrib = 0 ] whileFalse: [ sum := sum + contrib ].
	^ sum
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ln2Scaled136 [

	^ Ln2Scaled136 ifNil: [
		  Ln2Scaled136 := 2 * (self fixed136AtanhSeriesForFraction: 1 / 3) ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> fixed136LnPositiveFloat: xFloat [

	| e m mf lnM |
	e := xFloat exponent.
	m := xFloat timesTwoPower: e negated.
	m > 1.4142135623730951 ifTrue: [
		m := m * 0.5.
		e := e + 1 ].
	mf := m asTrueFraction.
	lnM := 2 * (self fixed136AtanhSeriesForFraction: (mf - 1) / (mf + 1)).
	^ lnM + (e * self ln2Scaled136)
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> fixed136ExpReduced: r136 [

	| scale term sum j |
	scale := 1 bitShift: 136.
	term := scale.
	sum := scale.
	j := 0.
	[
		j := j + 1.
		term := (term * r136) quo: j * scale.
		term = 0 ] whileFalse: [ sum := sum + term ].
	^ sum
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> floatFromFixed136Exp: z136 [

	| ln2 k r136 sum shift |
	ln2 := self ln2Scaled136.
	z136 > (1024 * ln2) ifTrue: [ ^ Float infinity ].
	z136 < (-1076 * ln2) ifTrue: [ ^ 0.0 ].
	k := (z136 + (ln2 // 2)) // ln2.
	r136 := z136 - (k * ln2).
	sum := self fixed136ExpReduced: r136.
	shift := k - 136.
	^ shift >= 0
		  ifTrue: [ (sum bitShift: shift) asFloat ]
		  ifFalse: [ (sum / (1 bitShift: shift negated)) asFloat ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Exp: xFloat [

	| z136 |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ 1.0 ].
	xFloat isInfinite ifTrue: [
		^ xFloat > 0.0 ifTrue: [ Float infinity ] ifFalse: [ 0.0 ] ].
	xFloat > 709.8 ifTrue: [ ^ Float infinity ].
	xFloat < -745.2 ifTrue: [ ^ 0.0 ].
	z136 := (xFloat asTrueFraction * (1 bitShift: 136)) // 1.
	^ self floatFromFixed136Exp: z136
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Exp2: xFloat [

	| z136 |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ 1.0 ].
	xFloat isInfinite ifTrue: [
		^ xFloat > 0.0 ifTrue: [ Float infinity ] ifFalse: [ 0.0 ] ].
	xFloat >= 1024.0 ifTrue: [ ^ Float infinity ].
	xFloat < -1075.0 ifTrue: [ ^ 0.0 ].
	xFloat = xFloat truncated asFloat ifTrue: [
		^ 1.0 timesTwoPower: xFloat truncated ].
	z136 := (xFloat asTrueFraction * self ln2Scaled136) // 1.
	^ self floatFromFixed136Exp: z136
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Expm1: xFloat [

	| scale ax r136 term sum j ln2 z136 k expR expScaled |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ xFloat ].
	xFloat isInfinite ifTrue: [
		^ xFloat > 0.0 ifTrue: [ Float infinity ] ifFalse: [ -1.0 ] ].
	xFloat > 709.8 ifTrue: [ ^ Float infinity ].
	xFloat < -38.0 ifTrue: [ ^ -1.0 ].
	ax := xFloat abs.
	ax < 1.0e-18 ifTrue: [ ^ xFloat ].
	scale := 1 bitShift: 136.
	ax <= 0.5 ifTrue: [
		r136 := (xFloat asTrueFraction * scale) // 1.
		term := r136.
		sum := r136.
		j := 1.
		[
			j := j + 1.
			term := (term * r136) quo: j * scale.
			term = 0 ] whileFalse: [ sum := sum + term ].
		^ (sum / scale) asFloat ].
	ln2 := self ln2Scaled136.
	z136 := (xFloat asTrueFraction * scale) // 1.
	k := (z136 + (ln2 // 2)) // ln2.
	r136 := z136 - (k * ln2).
	expR := self fixed136ExpReduced: r136.
	expScaled := k >= 0
		             ifTrue: [ (expR bitShift: k) - scale ]
		             ifFalse: [ (expR / (1 bitShift: k negated)) - scale ].
	^ (expScaled / scale) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Log1p: xFloat [

	| scale ax xf u onePlusX e mFrac ln136 |
	(xFloat isNaN or: [ xFloat < -1.0 ]) ifTrue: [ ^ Float nan ].
	xFloat = -1.0 ifTrue: [ ^ Float negativeInfinity ].
	(xFloat = 0.0 or: [ xFloat isInfinite ]) ifTrue: [ ^ xFloat ].
	ax := xFloat abs.
	ax < 1.0e-18 ifTrue: [ ^ xFloat ].
	scale := 1 bitShift: 136.
	ax <= 0.5 ifTrue: [
		xf := xFloat asTrueFraction.
		u := xf / (2 + xf).
		^ ((2 * (self fixed136AtanhSeriesForFraction: u)) / scale) asFloat ].
	xFloat > 1.0e20 ifTrue: [
		^ ((self fixed136LnPositiveFloat: xFloat) / scale) asFloat ].
	onePlusX := 1 + xFloat asTrueFraction.
	e := (1.0 + xFloat) exponent.
	mFrac := onePlusX * (2 raisedToInteger: e negated).
	mFrac > (1414213562373095 / 1000000000000000) ifTrue: [
		mFrac := mFrac / 2.
		e := e + 1 ].
	ln136 := 2 * (self fixed136AtanhSeriesForFraction: (mFrac - 1) / (mFrac + 1))
	         + (e * self ln2Scaled136).
	^ (ln136 / scale) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> hyperbolicAcosh: xFloat [

	| scale t |
	(xFloat isNaN or: [ xFloat < 1.0 ]) ifTrue: [ ^ Float nan ].
	xFloat = 1.0 ifTrue: [ ^ 0.0 ].
	xFloat isInfinite ifTrue: [ ^ Float infinity ].
	scale := 1 bitShift: 136.
	xFloat > 1.0e8 ifTrue: [
		^ (((self fixed136LnPositiveFloat: xFloat) + self ln2Scaled136) / scale) asFloat ].
	t := xFloat - 1.0.
	^ self ieee754Log1p: t + (2.0 * t + (t * t)) sqrt
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> hyperbolicAsinh: xFloat [

	| ax scale t res |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	(xFloat = 0.0 or: [ xFloat isInfinite ]) ifTrue: [ ^ xFloat ].
	ax := xFloat abs.
	ax < 1.0e-9 ifTrue: [ ^ xFloat ].
	scale := 1 bitShift: 136.
	res := ax > 1.0e8
		       ifTrue: [
			       (((self fixed136LnPositiveFloat: ax) + self ln2Scaled136) / scale) asFloat ]
		       ifFalse: [
			       t := ax * ax.
			       self ieee754Log1p: ax + (t / (1.0 + (1.0 + t) sqrt)) ].
	^ self withSignOf: xFloat magnitude: res
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> hyperbolicAtanh: xFloat [

	| ax scale res |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ xFloat ].
	ax := xFloat abs.
	ax > 1.0 ifTrue: [ ^ Float nan ].
	ax = 1.0 ifTrue: [
		^ xFloat > 0.0 ifTrue: [ Float infinity ] ifFalse: [ Float negativeInfinity ] ].
	ax < 1.0e-9 ifTrue: [ ^ xFloat ].
	scale := 1 bitShift: 136.
	ax <= 0.5 ifTrue: [
		^ ((self fixed136AtanhSeriesForFraction: xFloat asTrueFraction) / scale) asFloat ].
	res := 0.5 * (self ieee754Log1p: 2.0 * ax / (1.0 - ax)).
	^ self withSignOf: xFloat magnitude: res
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> hyperbolicCosh: xFloat [

	| ax z136 |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ 1.0 ].
	xFloat isInfinite ifTrue: [ ^ Float infinity ].
	ax := xFloat abs.
	ax > 710.48 ifTrue: [ ^ Float infinity ].
	z136 := (ax asTrueFraction * (1 bitShift: 136)) // 1.
	ax > 40.0 ifTrue: [
		^ self floatFromFixed136Exp: z136 - self ln2Scaled136 ].
	^ (0.5 asTrueFraction
		   * ((self ieee754Exp: ax) asTrueFraction + (self ieee754Exp: 0.0 - ax) asTrueFraction))
		  asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> hyperbolicSinh: xFloat [

	| ax em1 ef res z136 |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	(xFloat = 0.0 or: [ xFloat isInfinite ]) ifTrue: [ ^ xFloat ].
	ax := xFloat abs.
	ax < 1.0e-9 ifTrue: [ ^ xFloat ].
	ax > 710.48 ifTrue: [
		^ xFloat > 0.0
			  ifTrue: [ Float infinity ]
			  ifFalse: [ Float negativeInfinity ] ].
	ax > 40.0 ifTrue: [
		z136 := (ax asTrueFraction * (1 bitShift: 136)) // 1.
		res := self floatFromFixed136Exp: z136 - self ln2Scaled136.
		^ self withSignOf: xFloat magnitude: res ].
	em1 := self ieee754Expm1: ax.
	ef := em1 asTrueFraction.
	res := ((ef + (ef / (1 + ef))) / 2) asFloat.
	^ self withSignOf: xFloat magnitude: res
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> hyperbolicTanh: xFloat [

	| ax em1 ef res |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ xFloat ].
	xFloat >= 20.0 ifTrue: [ ^ 1.0 ].
	xFloat <= -20.0 ifTrue: [ ^ -1.0 ].
	ax := xFloat abs.
	ax < 1.0e-9 ifTrue: [ ^ xFloat ].
	em1 := self ieee754Expm1: 2.0 * ax.
	ef := em1 asTrueFraction.
	res := (ef / (ef + 2)) asFloat.
	^ self withSignOf: xFloat magnitude: res
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> fixedAtanReciprocal: invInteger bits: bitCount [

	| scale term total invSq k sign contrib |
	scale := 1 bitShift: bitCount.
	term := scale quo: invInteger.
	total := term.
	invSq := invInteger * invInteger.
	k := 0.
	sign := -1.
	[
		k := k + 1.
		term := term quo: invSq.
		contrib := term quo: 2 * k + 1.
		contrib = 0 ] whileFalse: [
		total := total + (sign * contrib).
		sign := 0 - sign ].
	^ total
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> halfPiScaled1344 [

	^ HalfPiScaled1344 ifNil: [
		  HalfPiScaled1344 := 2 * (4 * (self fixedAtanReciprocal: 5 bits: 1344)
			                       - (self fixedAtanReciprocal: 239 bits: 1344)) ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> halfPiScaled200 [

	^ self halfPiScaled1344 quo: (1 bitShift: 1344 - 200)
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> fixed200AtanNumerator: numInt denominator: denInt [

	| halfPi200 scale200 u200 u2 term sum k sign contrib |
	numInt = 0 ifTrue: [ ^ 0 ].
	halfPi200 := self halfPiScaled200.
	numInt > denInt ifTrue: [
		^ halfPi200 - (self fixed200AtanNumerator: denInt denominator: numInt) ].
	numInt = denInt ifTrue: [ ^ halfPi200 // 2 ].
	12 * numInt > (5 * denInt) ifTrue: [
		^ (halfPi200 // 2)
		  - (self fixed200AtanNumerator: denInt - numInt denominator: denInt + numInt) ].
	scale200 := 1 bitShift: 200.
	u200 := (numInt * scale200) quo: denInt.
	u2 := (u200 * u200) quo: scale200.
	term := u200.
	sum := u200.
	k := 0.
	sign := -1.
	[
		k := k + 1.
		term := (term * u2) quo: scale200.
		contrib := term quo: 2 * k + 1.
		contrib = 0 ] whileFalse: [
		sum := sum + (sign * contrib).
		sign := 0 - sign ].
	^ sum
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Asin: xFloat [

	| ax scale200 halfPi200 xf x200 s200 theta200 mag |
	xFloat isFinite ifFalse: [ ^ Float nan ].
	ax := xFloat abs.
	ax > 1.0 ifTrue: [ ^ Float nan ].
	(xFloat = 0.0 or: [ ax < 1.0e-21 ]) ifTrue: [ ^ xFloat ].
	scale200 := 1 bitShift: 200.
	halfPi200 := self halfPiScaled200.
	ax = 1.0 ifTrue: [
		^ self withSignOf: xFloat magnitude: (halfPi200 / scale200) asFloat ].
	xf := ax asTrueFraction.
	x200 := (xf * scale200) asInteger.
	s200 := (((1 - xf) * (1 + xf)) * (1 bitShift: 400)) asInteger sqrtFloor.
	theta200 := self fixed200AtanNumerator: x200 denominator: s200.
	mag := (theta200 / scale200) asFloat.
	^ self withSignOf: xFloat magnitude: mag
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Acos: xFloat [

	| ax scale200 halfPi200 xf x200 s200 theta200 out200 |
	xFloat isFinite ifFalse: [ ^ Float nan ].
	ax := xFloat abs.
	ax > 1.0 ifTrue: [ ^ Float nan ].
	xFloat = 1.0 ifTrue: [ ^ 0.0 ].
	scale200 := 1 bitShift: 200.
	halfPi200 := self halfPiScaled200.
	xFloat = -1.0 ifTrue: [ ^ ((2 * halfPi200) / scale200) asFloat ].
	(xFloat = 0.0 or: [ ax < 1.0e-21 ]) ifTrue: [
		x200 := (xFloat asTrueFraction * scale200) // 1.
		^ ((halfPi200 - x200) / scale200) asFloat ].
	xf := ax asTrueFraction.
	x200 := (xf * scale200) asInteger.
	s200 := (((1 - xf) * (1 + xf)) * (1 bitShift: 400)) asInteger sqrtFloor.
	theta200 := self fixed200AtanNumerator: s200 denominator: x200.
	out200 := xFloat > 0.0
		          ifTrue: [ theta200 ]
		          ifFalse: [ 2 * halfPi200 - theta200 ].
	^ (out200 / scale200) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Atan: xFloat [

	| ax scale200 xf theta200 |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	ax := xFloat abs.
	(xFloat = 0.0 or: [ ax < 1.0e-21 ]) ifTrue: [ ^ xFloat ].
	scale200 := 1 bitShift: 200.
	xFloat isInfinite ifTrue: [
		^ self withSignOf: xFloat magnitude: (self halfPiScaled200 / scale200) asFloat ].
	xf := ax asTrueFraction.
	theta200 := self fixed200AtanNumerator: xf numerator denominator: xf denominator.
	^ self withSignOf: xFloat magnitude: (theta200 / scale200) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Atan2: yFloat with: xFloat [

	| yNeg xNeg scale200 halfPi200 mag ratio theta200 angle200 |
	(yFloat isNaN or: [ xFloat isNaN ]) ifTrue: [ ^ Float nan ].
	yNeg := ((yFloat at: 1) bitShift: -31) = 1.
	xNeg := ((xFloat at: 1) bitShift: -31) = 1.
	scale200 := 1 bitShift: 200.
	halfPi200 := self halfPiScaled200.
	yFloat isInfinite ifTrue: [
		mag := xFloat isInfinite
			       ifTrue: [
				       xNeg
					       ifTrue: [ ((3 * halfPi200) / (2 * scale200)) asFloat ]
					       ifFalse: [ (halfPi200 / (2 * scale200)) asFloat ] ]
			       ifFalse: [ (halfPi200 / scale200) asFloat ].
		^ yNeg ifTrue: [ 0.0 - mag ] ifFalse: [ mag ] ].
	xFloat isInfinite ifTrue: [
		^ xNeg
			  ifTrue: [
				  mag := ((2 * halfPi200) / scale200) asFloat.
				  yNeg ifTrue: [ 0.0 - mag ] ifFalse: [ mag ] ]
			  ifFalse: [ yNeg ifTrue: [ self negativeZero ] ifFalse: [ 0.0 ] ] ].
	yFloat = 0.0 ifTrue: [
		^ xNeg
			  ifTrue: [
				  mag := ((2 * halfPi200) / scale200) asFloat.
				  yNeg ifTrue: [ 0.0 - mag ] ifFalse: [ mag ] ]
			  ifFalse: [ yFloat ] ].
	xFloat = 0.0 ifTrue: [
		mag := (halfPi200 / scale200) asFloat.
		^ yNeg ifTrue: [ 0.0 - mag ] ifFalse: [ mag ] ].
	ratio := yFloat abs asTrueFraction / xFloat abs asTrueFraction.
	xNeg
		ifFalse: [
			(ratio numerator bitShift: 30) < ratio denominator ifTrue: [
				^ self withSignOf: yFloat magnitude: ratio asFloat ] ]
		ifTrue: [
			(ratio numerator bitShift: 60) < ratio denominator ifTrue: [
				mag := ((2 * halfPi200) / scale200) asFloat.
				^ yNeg ifTrue: [ 0.0 - mag ] ifFalse: [ mag ] ] ].
	theta200 := self fixed200AtanNumerator: ratio numerator denominator: ratio denominator.
	angle200 := xNeg
		            ifTrue: [ 2 * halfPi200 - theta200 ]
		            ifFalse: [ theta200 ].
	mag := (angle200 / scale200) asFloat.
	^ yNeg ifTrue: [ 0.0 - mag ] ifFalse: [ mag ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> payneHanekSinCos168For: xFloat [

	| hp xScaled k rem r168 scale168 r2 term s168 c168 j |
	hp := self halfPiScaled1344.
	xScaled := (xFloat asTrueFraction * (1 bitShift: 1344)) asInteger.
	k := xScaled >= 0
		     ifTrue: [ (xScaled + (hp // 2)) // hp ]
		     ifFalse: [ 0 - (((0 - xScaled) + (hp // 2)) // hp) ].
	rem := xScaled - (k * hp).
	r168 := rem quo: (1 bitShift: 1344 - 168).
	scale168 := 1 bitShift: 168.
	r2 := (r168 * r168) // scale168.
	term := r168.
	s168 := r168.
	j := 1.
	[
		term := 0 - ((term * r2) quo: 2 * j * (2 * j + 1) * scale168).
		term = 0 ] whileFalse: [
		s168 := s168 + term.
		j := j + 1 ].
	term := scale168.
	c168 := scale168.
	j := 1.
	[
		term := 0 - ((term * r2) quo: (2 * j - 1) * (2 * j) * scale168).
		term = 0 ] whileFalse: [
		c168 := c168 + term.
		j := j + 1 ].
	^ {
		  (k bitAnd: 3).
		  s168.
		  c168 }
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Sin: xFloat [

	| scale168 qsc q s168 c168 |
	xFloat isFinite ifFalse: [ ^ Float nan ].
	(xFloat = 0.0 or: [ xFloat abs < 1.0e-18 ]) ifTrue: [ ^ xFloat ].
	scale168 := 1 bitShift: 168.
	qsc := self payneHanekSinCos168For: xFloat.
	q := qsc first.
	s168 := qsc second.
	c168 := qsc third.
	q = 0 ifTrue: [ ^ (s168 / scale168) asFloat ].
	q = 1 ifTrue: [ ^ (c168 / scale168) asFloat ].
	q = 2 ifTrue: [ ^ ((0 - s168) / scale168) asFloat ].
	^ ((0 - c168) / scale168) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Cos: xFloat [

	| scale168 qsc q s168 c168 |
	xFloat isFinite ifFalse: [ ^ Float nan ].
	(xFloat = 0.0 or: [ xFloat abs < 1.0e-18 ]) ifTrue: [ ^ 1.0 ].
	scale168 := 1 bitShift: 168.
	qsc := self payneHanekSinCos168For: xFloat.
	q := qsc first.
	s168 := qsc second.
	c168 := qsc third.
	q = 0 ifTrue: [ ^ (c168 / scale168) asFloat ].
	q = 1 ifTrue: [ ^ ((0 - s168) / scale168) asFloat ].
	q = 2 ifTrue: [ ^ ((0 - c168) / scale168) asFloat ].
	^ (s168 / scale168) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Tan: xFloat [

	| qsc q s168 c168 |
	xFloat isFinite ifFalse: [ ^ Float nan ].
	(xFloat = 0.0 or: [ xFloat abs < 1.0e-18 ]) ifTrue: [ ^ xFloat ].
	qsc := self payneHanekSinCos168For: xFloat.
	q := qsc first.
	s168 := qsc second.
	c168 := qsc third.
	(q = 0 or: [ q = 2 ]) ifTrue: [ ^ (s168 / c168) asFloat ].
	^ ((0 - c168) / s168) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Log: xFloat [

	(xFloat isNaN or: [ xFloat < 0.0 ]) ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ Float negativeInfinity ].
	xFloat isInfinite ifTrue: [ ^ Float infinity ].
	^ ((self fixed136LnPositiveFloat: xFloat) / (1 bitShift: 136)) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Log2: xFloat [

	(xFloat isNaN or: [ xFloat < 0.0 ]) ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ Float negativeInfinity ].
	xFloat isInfinite ifTrue: [ ^ Float infinity ].
	^ ((self fixed136LnPositiveFloat: xFloat) / self ln2Scaled136) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Log10: xFloat [

	| ln10Scaled |
	(xFloat isNaN or: [ xFloat < 0.0 ]) ifTrue: [ ^ Float nan ].
	xFloat = 0.0 ifTrue: [ ^ Float negativeInfinity ].
	xFloat isInfinite ifTrue: [ ^ Float infinity ].
	ln10Scaled := self fixed136LnPositiveFloat: 10.0.
	^ ((self fixed136LnPositiveFloat: xFloat) / ln10Scaled) asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Cbrt: xFloat [

	| ax e3 m scale168 mScaled504 y168 mag |
	(xFloat isNaN or: [ xFloat = 0.0 or: [ xFloat isInfinite ] ]) ifTrue: [ ^ xFloat ].
	ax := xFloat abs.
	e3 := ax exponent // 3.
	m := ax timesTwoPower: e3 * -3.
	scale168 := 1 bitShift: 168.
	mScaled504 := (m asTrueFraction * (1 bitShift: 504)) asInteger.
	y168 := ((m raisedTo: 1.0 / 3.0) asTrueFraction * scale168) asInteger max: 1.
	2 timesRepeat: [
		y168 := ((2 * y168) + (mScaled504 quo: (y168 * y168))) quo: 3 ].
	mag := (y168 / scale168) asFloat timesTwoPower: e3.
	^ self withSignOf: xFloat magnitude: mag
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Floor: xFloat [

	xFloat isFinite ifFalse: [ ^ xFloat ].
	xFloat = 0.0 ifTrue: [ ^ xFloat ].
	^ xFloat floor asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Ceil: xFloat [

	| c |
	xFloat isFinite ifFalse: [ ^ xFloat ].
	xFloat = 0.0 ifTrue: [ ^ xFloat ].
	c := xFloat ceiling asFloat.
	^ (c = 0.0 and: [ xFloat < 0.0 ])
		  ifTrue: [ self negativeZero ]
		  ifFalse: [ c ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Trunc: xFloat [

	| t |
	xFloat isFinite ifFalse: [ ^ xFloat ].
	xFloat = 0.0 ifTrue: [ ^ xFloat ].
	t := xFloat truncated asFloat.
	^ (t = 0.0 and: [ xFloat < 0.0 ])
		  ifTrue: [ self negativeZero ]
		  ifFalse: [ t ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Round: xFloat [

	| ax n frac mag |
	xFloat isFinite ifFalse: [ ^ xFloat ].
	ax := xFloat abs.
	(xFloat = 0.0 or: [ ax >= 4503599627370496.0 ]) ifTrue: [ ^ xFloat ].
	n := ax floor.
	frac := ax - n asFloat.
	mag := frac >= 0.5
		       ifTrue: [ (n + 1) asFloat ]
		       ifFalse: [ n asFloat ].
	^ self withSignOf: xFloat magnitude: mag
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Rint: xFloat [

	| ax n frac mag |
	xFloat isFinite ifFalse: [ ^ xFloat ].
	ax := xFloat abs.
	(xFloat = 0.0 or: [ ax >= 4503599627370496.0 ]) ifTrue: [ ^ xFloat ].
	n := ax floor.
	frac := ax - n asFloat.
	mag := (frac > 0.5 or: [ frac = 0.5 and: [ n odd ] ])
		       ifTrue: [ (n + 1) asFloat ]
		       ifFalse: [ n asFloat ].
	^ self withSignOf: xFloat magnitude: mag
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Fmod: xFloat with: yFloat [

	| xf yf q rem |
	(xFloat isNaN or: [ yFloat isNaN or: [ xFloat isInfinite or: [ yFloat = 0.0 ] ] ])
		ifTrue: [ ^ Float nan ].
	(xFloat = 0.0 or: [ yFloat isInfinite ]) ifTrue: [ ^ xFloat ].
	xf := xFloat abs asTrueFraction.
	yf := yFloat abs asTrueFraction.
	q := xf quo: yf.
	rem := (xf - (q * yf)) asFloat.
	^ self withSignOf: xFloat magnitude: rem
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Remainder: xFloat with: yFloat [

	| xf yf qFloor r twoR n rem |
	(xFloat isNaN or: [ yFloat isNaN or: [ xFloat isInfinite or: [ yFloat = 0.0 ] ] ])
		ifTrue: [ ^ Float nan ].
	(xFloat = 0.0 or: [ yFloat isInfinite ]) ifTrue: [ ^ xFloat ].
	xf := xFloat asTrueFraction.
	yf := yFloat abs asTrueFraction.
	qFloor := xf // yf.
	r := xf - (qFloor * yf).
	twoR := r * 2.
	n := (twoR > yf or: [ twoR = yf and: [ qFloor odd ] ])
		     ifTrue: [ qFloor + 1 ]
		     ifFalse: [ qFloor ].
	rem := (xf - (n * yf)) asFloat.
	rem = 0.0 ifTrue: [ ^ self withSignOf: xFloat magnitude: 0.0 ].
	^ rem
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> saturateFloatToInt32: aFloat [

	aFloat isNaN ifTrue: [ ^ 0 ].
	aFloat >= 2147483647.0 ifTrue: [ ^ 2147483647 ].
	aFloat <= -2147483648.0 ifTrue: [ ^ -2147483648 ].
	^ aFloat truncated
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Ldexp: xFloat exp: nFloat [

	| exp32 ni res |
	xFloat isNaN ifTrue: [ ^ Float nan ].
	exp32 := self saturateFloatToInt32: nFloat.
	(xFloat = 0.0 or: [ xFloat isInfinite or: [ exp32 = 0 ] ]) ifTrue: [ ^ xFloat ].
	ni := (exp32 max: -4096) min: 4096.
	res := xFloat timesTwoPower: ni.
	(res = 0.0 and: [ xFloat < 0.0 ]) ifTrue: [ ^ self negativeZero ].
	^ res
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Nextafter: xFloat toward: yFloat [

	| hi lo bits64 step newBits out |
	(xFloat isNaN or: [ yFloat isNaN ]) ifTrue: [ ^ Float nan ].
	xFloat = yFloat ifTrue: [ ^ yFloat ].
	xFloat = 0.0 ifTrue: [
		^ yFloat > 0.0
			  ifTrue: [ 1.0 timesTwoPower: -1074 ]
			  ifFalse: [ -1.0 timesTwoPower: -1074 ] ].
	hi := xFloat at: 1.
	lo := xFloat at: 2.
	bits64 := (hi bitShift: 32) + lo.
	step := (xFloat > 0.0) = (yFloat > xFloat)
		        ifTrue: [ 1 ]
		        ifFalse: [ -1 ].
	newBits := bits64 + step.
	out := Float basicNew: 2.
	out
		at: 1 put: ((newBits bitShift: -32) bitAnd: 16rFFFFFFFF);
		at: 2 put: (newBits bitAnd: 16rFFFFFFFF).
	^ out
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Fma: aFloat mul: bFloat add: cFloat [

	| prod prodZero exact |
	(aFloat isNaN or: [ bFloat isNaN or: [ cFloat isNaN ] ]) ifTrue: [ ^ Float nan ].
	(aFloat isInfinite or: [ bFloat isInfinite ]) ifTrue: [
		(aFloat = 0.0 or: [ bFloat = 0.0 ]) ifTrue: [ ^ Float nan ].
		prod := aFloat * bFloat.
		(cFloat isInfinite and: [ (prod > 0.0) ~= (cFloat > 0.0) ]) ifTrue: [ ^ Float nan ].
		^ prod ].
	cFloat isInfinite ifTrue: [ ^ cFloat ].
	(aFloat = 0.0 or: [ bFloat = 0.0 ]) ifTrue: [
		prodZero := (((aFloat at: 1) bitXor: (bFloat at: 1)) bitShift: -31) = 1
			            ifTrue: [ self negativeZero ]
			            ifFalse: [ 0.0 ].
		^ cFloat = 0.0
			  ifTrue: [ prodZero + cFloat ]
			  ifFalse: [ cFloat ] ].
	exact := aFloat asTrueFraction * bFloat asTrueFraction + cFloat asTrueFraction.
	exact = 0 ifTrue: [ ^ 0.0 ].
	^ exact asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Hypot: xFloat with: yFloat [

	| ax ay hi lo sumSq num den shiftPairs scaledNum q qRem root exactOrSticky |
	(xFloat isInfinite or: [ yFloat isInfinite ]) ifTrue: [ ^ Float infinity ].
	(xFloat isNaN or: [ yFloat isNaN ]) ifTrue: [ ^ Float nan ].
	ax := xFloat abs.
	ay := yFloat abs.
	hi := ax max: ay.
	lo := ax min: ay.
	hi = 0.0 ifTrue: [ ^ 0.0 ].
	lo = 0.0 ifTrue: [ ^ hi ].
	sumSq := xFloat asTrueFraction squared + yFloat asTrueFraction squared.
	num := sumSq numerator.
	den := sumSq denominator.
	shiftPairs := (120 - ((num highBit - den highBit) // 2)) max: 0.
	scaledNum := num bitShift: 2 * shiftPairs.
	q := scaledNum // den.
	qRem := scaledNum \\ den.
	root := q sqrtFloor.
	exactOrSticky := (root * root < q or: [ qRem > 0 ])
		                 ifTrue: [ ((root bitShift: 1) + 1) / (1 bitShift: shiftPairs + 1) ]
		                 ifFalse: [ root / (1 bitShift: shiftPairs) ].
	^ exactOrSticky asFloat
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> ieee754Pow: xFloat raisedTo: yFloat [

	| isInt isOddInt ax e yi mag lnX136 z136 |
	yFloat = 0.0 ifTrue: [ ^ 1.0 ].
	xFloat = 1.0 ifTrue: [ ^ 1.0 ].
	(xFloat isNaN or: [ yFloat isNaN ]) ifTrue: [ ^ Float nan ].
	isInt := yFloat isFinite and: [
		         yFloat abs >= 9007199254740992.0 or: [ yFloat = yFloat truncated asFloat ] ].
	isOddInt := isInt and: [
		            yFloat abs < 9007199254740992.0 and: [
			            (yFloat truncated abs bitAnd: 1) = 1 ] ].
	xFloat = 0.0 ifTrue: [
		| xNeg |
		xNeg := ((xFloat at: 1) bitShift: -31) = 1.
		^ yFloat < 0.0
			  ifTrue: [
				  (xNeg and: [ isOddInt ])
					  ifTrue: [ Float negativeInfinity ]
					  ifFalse: [ Float infinity ] ]
			  ifFalse: [
				  (xNeg and: [ isOddInt ])
					  ifTrue: [ self negativeZero ]
					  ifFalse: [ 0.0 ] ] ].
	yFloat isInfinite ifTrue: [
		ax := xFloat abs.
		ax = 1.0 ifTrue: [ ^ 1.0 ].
		^ (ax > 1.0) = (yFloat > 0.0)
			  ifTrue: [ Float infinity ]
			  ifFalse: [ 0.0 ] ].
	xFloat isInfinite ifTrue: [
		xFloat > 0.0 ifTrue: [
			^ yFloat > 0.0
				  ifTrue: [ Float infinity ]
				  ifFalse: [ 0.0 ] ].
		^ yFloat > 0.0
			  ifTrue: [
				  isOddInt
					  ifTrue: [ Float negativeInfinity ]
					  ifFalse: [ Float infinity ] ]
			  ifFalse: [
				  isOddInt
					  ifTrue: [ self negativeZero ]
					  ifFalse: [ 0.0 ] ] ].
	(xFloat < 0.0 and: [ isInt not ]) ifTrue: [ ^ Float nan ].
	ax := xFloat abs.
	(isInt and: [ yFloat abs <= 4096.0 ]) ifTrue: [
		e := ax exponent.
		yi := yFloat truncated.
		((yi > 0 and: [ yi * e > 1024 ]) or: [ yi < 0 and: [ yi * (e + 1) > 1024 ] ])
			ifTrue: [
				^ (xFloat < 0.0 and: [ isOddInt ])
					  ifTrue: [ Float negativeInfinity ]
					  ifFalse: [ Float infinity ] ].
		((yi > 0 and: [ yi * (e + 1) < -1076 ]) or: [ yi < 0 and: [ yi * e < -1076 ] ])
			ifTrue: [
				^ (xFloat < 0.0 and: [ isOddInt ])
					  ifTrue: [ self negativeZero ]
					  ifFalse: [ 0.0 ] ].
		mag := (ax asTrueFraction raisedToInteger: yi) asFloat.
		^ (xFloat < 0.0 and: [ isOddInt ])
			  ifTrue: [ mag = 0.0 ifTrue: [ self negativeZero ] ifFalse: [ 0.0 - mag ] ]
			  ifFalse: [ mag ] ].
	lnX136 := self fixed136LnPositiveFloat: ax.
	z136 := (lnX136 * yFloat asTrueFraction) // 1.
	mag := self floatFromFixed136Exp: z136.
	^ (xFloat < 0.0 and: [ isOddInt ])
		  ifTrue: [ mag = 0.0 ifTrue: [ self negativeZero ] ifFalse: [ 0.0 - mag ] ]
		  ifFalse: [ mag ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> builtInUnaryMathTable [

	^ UnaryMathTable ifNil: [
		  UnaryMathTable := Dictionary new
			                    at: 'sin' put: [ :x | self ieee754Sin: x ];
		  at: 'cos' put: [ :x | self ieee754Cos: x ];
		  at: 'tan' put: [ :x | self ieee754Tan: x ];
		  at: 'asin' put: [ :x | self ieee754Asin: x ];
		  at: 'acos' put: [ :x | self ieee754Acos: x ];
		  at: 'atan' put: [ :x | self ieee754Atan: x ];
		  at: 'sinh' put: [ :x | self hyperbolicSinh: x ];
		  at: 'cosh' put: [ :x | self hyperbolicCosh: x ];
		  at: 'tanh' put: [ :x | self hyperbolicTanh: x ];
		  at: 'asinh' put: [ :x | self hyperbolicAsinh: x ];
		  at: 'acosh' put: [ :x | self hyperbolicAcosh: x ];
		  at: 'atanh' put: [ :x | self hyperbolicAtanh: x ];
		  at: 'exp' put: [ :x | self ieee754Exp: x ];
		  at: 'exp2' put: [ :x | self ieee754Exp2: x ];
		  at: 'expm1' put: [ :x | self ieee754Expm1: x ];
		  at: 'log' put: [ :x | self ieee754Log: x ];
		  at: 'log10' put: [ :x | self ieee754Log10: x ];
		  at: 'log2' put: [ :x | self ieee754Log2: x ];
		  at: 'log1p' put: [ :x | self ieee754Log1p: x ];
		  at: 'sqrt' put: [ :x |
			  (x isNaN or: [ x < 0.0 ])
				  ifTrue: [ Float nan ]
				  ifFalse: [ x = 0.0 ifTrue: [ x ] ifFalse: [ x sqrt ] ] ];
		  at: 'cbrt' put: [ :x | self ieee754Cbrt: x ];
		  at: 'fabs' put: [ :x | x = 0.0 ifTrue: [ 0.0 ] ifFalse: [ x abs ] ];
		  at: 'floor' put: [ :x | self ieee754Floor: x ];
		  at: 'ceil' put: [ :x | self ieee754Ceil: x ];
		  at: 'trunc' put: [ :x | self ieee754Trunc: x ];
		  at: 'round' put: [ :x | self ieee754Round: x ];
		  at: 'rint' put: [ :x | self ieee754Rint: x ];
		  at: 'nearbyint' put: [ :x | self ieee754Rint: x ];
		  yourself ]
]

{ #category : 'private - math' }
KaleidoscopeInterpreter class >> builtInBinaryMathTable [

	^ BinaryMathTable ifNil: [
		  BinaryMathTable := Dictionary new
			                     at: 'atan2' put: [ :y :x | self ieee754Atan2: y with: x ];
		  at: 'hypot' put: [ :x :y | self ieee754Hypot: x with: y ];
		  at: 'pow' put: [ :x :y | self ieee754Pow: x raisedTo: y ];
		  at: 'fmod' put: [ :x :y | self ieee754Fmod: x with: y ];
		  at: 'remainder' put: [ :x :y | self ieee754Remainder: x with: y ];
		  at: 'ldexp' put: [ :x :n | self ieee754Ldexp: x exp: n ];
		  at: 'scalbn' put: [ :x :n | self ieee754Ldexp: x exp: n ];
		  at: 'nextafter' put: [ :x :y | self ieee754Nextafter: x toward: y ];
		  at: 'fmin' put: [ :a :b |
			  a isNaN
				  ifTrue: [ b ]
				  ifFalse: [
					  b isNaN
						  ifTrue: [ a ]
						  ifFalse: [
							  (a = 0.0 and: [ b = 0.0 ])
								  ifTrue: [
									  (((a at: 1) bitOr: (b at: 1)) bitShift: -31) = 1
										  ifTrue: [ self negativeZero ]
										  ifFalse: [ 0.0 ] ]
								  ifFalse: [ a < b ifTrue: [ a ] ifFalse: [ b ] ] ] ] ];
		  at: 'fmax' put: [ :a :b |
			  a isNaN
				  ifTrue: [ b ]
				  ifFalse: [
					  b isNaN
						  ifTrue: [ a ]
						  ifFalse: [
							  (a = 0.0 and: [ b = 0.0 ])
								  ifTrue: [
									  (((a at: 1) bitAnd: (b at: 1)) bitShift: -31) = 1
										  ifTrue: [ self negativeZero ]
										  ifFalse: [ 0.0 ] ]
								  ifFalse: [ a > b ifTrue: [ a ] ifFalse: [ b ] ] ] ] ];
		  at: 'copysign' put: [ :x :y | self withSignOf: y magnitude: x abs ];
		  at: 'fdim' put: [ :a :b |
			  (a isNaN or: [ b isNaN ])
				  ifTrue: [ Float nan ]
				  ifFalse: [ a > b ifTrue: [ a - b ] ifFalse: [ 0.0 ] ] ];
		  yourself ]
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> customExternalSymbols: aCollection [

	customExternalSymbols := aCollection asSet
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> definitions: aDictionary [

	definitions := aDictionary
]

{ #category : 'private' }
KaleidoscopeInterpreter >> consumeExecutionStep [

	currentLoopSteps := currentLoopSteps + 1.
	currentLoopSteps > self maxLoopSteps ifTrue: [
		KaleidoscopeExecutionLimitError
			signalLimitKind: #loopBudget
			limit: self maxLoopSteps ].
	maxTileSteps ifNotNil: [ :tileCap |
		currentTileSteps := currentTileSteps + 1.
		currentTileSteps > tileCap ifTrue: [
			KaleidoscopeExecutionLimitError
				signalLimitKind: #loopBudget
				limit: tileCap ] ]
]

{ #category : 'evaluating' }
KaleidoscopeInterpreter >> evaluateAnonymousNodes: anonFunctionNodes [

	| last |
	last := nil.
	currentCallDepth := 0.
	currentLoopSteps := 0.
	currentTileSteps := 0.
	anonFunctionNodes do: [ :fnNode |
		environment := Dictionary new.
		last := (fnNode body acceptVisitor: self) asFloat ].
	^ last
]

{ #category : 'private' }
KaleidoscopeInterpreter >> evaluateBuiltInBinaryOperator: anOpString lhs: lhs rhs: rhs [

	anOpString = '+' ifTrue: [ ^ lhs + rhs ].
	anOpString = '-' ifTrue: [ ^ lhs - rhs ].
	anOpString = '*' ifTrue: [ ^ lhs * rhs ].
	anOpString = '<' ifTrue: [
		^ (lhs isNaN or: [ rhs isNaN ])
			  ifTrue: [ 1.0 ]
			  ifFalse: [ lhs < rhs ifTrue: [ 1.0 ] ifFalse: [ 0.0 ] ] ].
	^ nil
]

{ #category : 'evaluating' }
KaleidoscopeInterpreter >> evaluateCallNamed: aNameString arguments: argFloatArray at: aLocation [

	| fnNode savedEnv result |
	definitions at: aNameString ifPresent: [ :def | fnNode := def ].
	fnNode ifNotNil: [
		fnNode prototype arity = argFloatArray size ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Incorrect # arguments passed to ' , aNameString
				at: aLocation ].
		currentCallDepth := currentCallDepth + 1.
		currentCallDepth > self maxCallDepth ifTrue: [
			currentCallDepth := currentCallDepth - 1.
			KaleidoscopeExecutionLimitError
				signalLimitKind: #callDepth
				limit: self maxCallDepth ].
		savedEnv := environment.
		environment := Dictionary new.
		fnNode prototype argumentNames withIndexDo: [ :paramName :idx |
			environment at: paramName put: (ValueHolder new contents: (argFloatArray at: idx) asFloat) ].
		[
			self consumeExecutionStep.
			result := (fnNode body acceptVisitor: self) asFloat ]
			ensure: [
				environment := savedEnv.
				currentCallDepth := currentCallDepth - 1 ].
		^ result ].
	externals at: aNameString ifPresent: [ :proto |
		proto arity = argFloatArray size ifFalse: [
			KaleidoscopeCodegenError
				signal: 'Incorrect # arguments passed to ' , aNameString
				at: aLocation ].
		^ self
			  evaluateExternNamed: aNameString
			  arguments: argFloatArray
			  at: aLocation ].
	KaleidoscopeCodegenError
		signal: 'Unknown function referenced: ' , aNameString
		at: aLocation
]

{ #category : 'private' }
KaleidoscopeInterpreter >> evaluateExternNamed: aNameString arguments: argFloatArray at: aLocation [

	(customExternalSymbols includes: aNameString) ifFalse: [
		(aNameString = 'putchard' or: [ aNameString = 'printd' ]) ifTrue: [
			argFloatArray size = 1 ifFalse: [
				KaleidoscopeCodegenError
					signal: 'Built-in extern ' , aNameString , ' must declare 1 argument, got '
						, argFloatArray size asString
					at: aLocation ].
			^ aNameString = 'putchard'
				  ifTrue: [ outputBuffer recordPutchard: argFloatArray first ]
				  ifFalse: [ outputBuffer recordPrintd: argFloatArray first ] ].
		argFloatArray size = 1 ifTrue: [
			self class builtInUnaryMathTable
				at: aNameString
				ifPresent: [ :fn |
					^ [ (fn value: argFloatArray first) asFloat ]
						  on: DomainError , ZeroDivide , ArithmeticError
						  do: [ Float nan ] ] ].
		argFloatArray size = 2 ifTrue: [
			self class builtInBinaryMathTable
				at: aNameString
				ifPresent: [ :fn |
					^ [ (fn value: argFloatArray first value: argFloatArray second) asFloat ]
						  on: DomainError , ZeroDivide , ArithmeticError
						  do: [ Float nan ] ] ].
		(argFloatArray size = 3 and: [ aNameString = 'fma' ]) ifTrue: [
			^ self class
				  ieee754Fma: argFloatArray first
				  mul: argFloatArray second
				  add: argFloatArray third ] ].
	KaleidoscopeCodegenError
		signal: 'External C function ' , aNameString , ' requires ORC backend'
		at: aLocation
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> externals: aDictionary [

	externals := aDictionary
]

{ #category : 'private' }
KaleidoscopeInterpreter >> hasOperatorFunctionNamed: anOpFnName arity: anArity [

	definitions at: anOpFnName ifPresent: [ :fnNode |
		^ fnNode prototype arity = anArity ].
	externals at: anOpFnName ifPresent: [ :proto |
		^ proto arity = anArity ].
	^ false
]

{ #category : 'private' }
KaleidoscopeInterpreter >> ieee754Divide: aFloat by: bFloat [

	(aFloat isNaN or: [ bFloat isNaN ]) ifTrue: [ ^ Float nan ].
	bFloat = 0.0 ifTrue: [
		| aNeg bNeg |
		aFloat = 0.0 ifTrue: [ ^ Float nan ].
		aNeg := ((aFloat at: 1) bitShift: -31) = 1.
		bNeg := ((bFloat at: 1) bitShift: -31) = 1.
		^ (aNeg xor: bNeg)
			  ifTrue: [ Float negativeInfinity ]
			  ifFalse: [ Float infinity ] ].
	^ [ (aFloat / bFloat) asFloat ]
		  on: ZeroDivide , ArithmeticError
		  do: [ Float nan ]
]

{ #category : 'initialization' }
KaleidoscopeInterpreter >> initialize [

	super initialize.
	definitions := Dictionary new.
	externals := Dictionary new.
	customExternalSymbols := Set new.
	environment := Dictionary new.
	outputBuffer := KaleidoscopeOutputBuffer capacity: KaleidoscopeOutputBuffer maxNativeCapacity.
	maxCallDepth := 2048.
	maxLoopSteps := 10000000.
	maxTileSteps := nil.
	currentCallDepth := 0.
	currentLoopSteps := 0.
	currentTileSteps := 0
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> maxTileSteps [

	^ maxTileSteps
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> maxTileSteps: anIntegerOrNil [

	maxTileSteps := anIntegerOrNil ifNotNil: [ :v | v max: 1 ]
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> maxCallDepth [

	^ maxCallDepth ifNil: [ 2048 ]
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> maxCallDepth: anInteger [

	maxCallDepth := anInteger max: 1
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> maxLoopSteps [

	^ maxLoopSteps ifNil: [ 10000000 ]
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> maxLoopSteps: anInteger [

	maxLoopSteps := anInteger max: 1
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> outputBuffer [

	^ outputBuffer
]

{ #category : 'accessing' }
KaleidoscopeInterpreter >> outputBuffer: aKaleidoscopeOutputBuffer [

	outputBuffer := aKaleidoscopeOutputBuffer
]

{ #category : 'private' }
KaleidoscopeInterpreter >> isTruthy: aFloat [

	^ aFloat isNaN not and: [ aFloat ~= 0.0 ]
]

{ #category : 'private' }
KaleidoscopeInterpreter >> pushScopedCellNamed: aVarNameString initialValue: aFloat onto: aSavedCollection [

	| cell hadOld oldCell |
	cell := ValueHolder new contents: aFloat asFloat.
	hadOld := environment includesKey: aVarNameString.
	oldCell := environment at: aVarNameString ifAbsent: [ nil ].
	aSavedCollection add: { aVarNameString. hadOld. oldCell }.
	environment at: aVarNameString put: cell.
	^ cell
]

{ #category : 'private' }
KaleidoscopeInterpreter >> resetExecutionCounters [

	currentCallDepth := 0.
	currentLoopSteps := 0
]

{ #category : 'private' }
KaleidoscopeInterpreter >> resetTileSteps [

	currentTileSteps := 0
]

{ #category : 'private' }
KaleidoscopeInterpreter >> restoreScopedCellsFrom: aSavedCollection [

	aSavedCollection reverseDo: [ :entry |
		(entry at: 2)
			ifTrue: [ environment at: (entry at: 1) put: (entry at: 3) ]
			ifFalse: [ environment removeKey: (entry at: 1) ifAbsent: [ ] ] ]
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitBinaryExprNode: aNode [

	| op lhs rhs |
	op := aNode operator.
	op = '=' ifTrue: [
		| cell |
		aNode lhs isVariableExpr ifFalse: [
			KaleidoscopeCodegenError
				signal: 'destination of ''='' must be a variable'
				at: aNode location ].
		cell := environment at: aNode lhs name ifAbsent: [
			        KaleidoscopeCodegenError
				        signal: 'Unknown variable name: ' , aNode lhs name
				        at: aNode lhs location ].
		rhs := (aNode rhs acceptVisitor: self) asFloat.
		cell contents: rhs.
		^ rhs ].
	lhs := (aNode lhs acceptVisitor: self) asFloat.
	rhs := (aNode rhs acceptVisitor: self) asFloat.
	(self evaluateBuiltInBinaryOperator: op lhs: lhs rhs: rhs) ifNotNil: [ :builtInVal |
		^ builtInVal ].
	(op = '/' and: [ (self hasOperatorFunctionNamed: 'binary/' arity: 2) not ]) ifTrue: [
		^ self ieee754Divide: lhs by: rhs ].
	^ self
		  evaluateCallNamed: 'binary' , op
		  arguments: { lhs. rhs }
		  at: aNode location
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitCallExprNode: aNode [

	| argVals |
	argVals := aNode arguments collect: [ :arg | (arg acceptVisitor: self) asFloat ].
	^ self
		  evaluateCallNamed: aNode callee
		  arguments: argVals
		  at: aNode location
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitForExprNode: aNode [

	| varName startVal saved cell keepGoing |
	varName := aNode variableName.
	startVal := (aNode startExpr acceptVisitor: self) asFloat.
	saved := OrderedCollection new: 1.
	cell := self
		        pushScopedCellNamed: varName
		        initialValue: startVal
		        onto: saved.
	[
		keepGoing := true.
		[ keepGoing ] whileTrue: [
			| stepVal endCondVal |
			self consumeExecutionStep.
			aNode bodyExpr acceptVisitor: self.
			stepVal := aNode stepExpr
				           ifNotNil: [ :se | (se acceptVisitor: self) asFloat ]
				           ifNil: [ 1.0 ].
			endCondVal := (aNode endExpr acceptVisitor: self) asFloat.
			cell contents: cell contents + stepVal.
			keepGoing := self isTruthy: endCondVal ] ]
		ensure: [ self restoreScopedCellsFrom: saved ].
	^ 0.0
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitIfExprNode: aNode [

	| condVal |
	condVal := (aNode conditionExpr acceptVisitor: self) asFloat.
	^ (self isTruthy: condVal)
		  ifTrue: [ (aNode thenExpr acceptVisitor: self) asFloat ]
		  ifFalse: [ (aNode elseExpr acceptVisitor: self) asFloat ]
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitNumberExprNode: aNode [

	^ aNode value asFloat
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitUnaryExprNode: aNode [

	| val op |
	val := (aNode operand acceptVisitor: self) asFloat.
	op := aNode operator.
	(op = '-' and: [ (self hasOperatorFunctionNamed: 'unary-' arity: 1) not ]) ifTrue: [
		^ 0.0 - val ].
	^ self
		  evaluateCallNamed: 'unary' , op
		  arguments: { val }
		  at: aNode location
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitVarInExprNode: aNode [

	| saved |
	saved := OrderedCollection new: aNode bindings size.
	^ [
		  aNode bindings do: [ :assoc |
			  | initVal |
			  initVal := assoc value
				             ifNotNil: [ :initNode | (initNode acceptVisitor: self) asFloat ]
				             ifNil: [ 0.0 ].
			  self
				  pushScopedCellNamed: assoc key
				  initialValue: initVal
				  onto: saved ].
		  (aNode bodyExpr acceptVisitor: self) asFloat ]
		  ensure: [ self restoreScopedCellsFrom: saved ]
]

{ #category : 'visiting' }
KaleidoscopeInterpreter >> visitVariableExprNode: aNode [

	| cell |
	cell := environment at: aNode name ifAbsent: [
		        KaleidoscopeCodegenError
			        signal: 'Unknown variable name: ' , aNode name
			        at: aNode location ].
	^ cell contents
]
