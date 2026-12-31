Extension { #name : 'KaleidoscopeEvalResult' }

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeEvalResult >> inspectionAST: aBuilder [

	<inspectorPresentationOrder: 30 title: 'Kaleidoscope AST'>
	^ KaleidoscopeWorkbenchPresenter
		  newASTTreeTableOn: aBuilder
		  roots: self astNodes
]

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeEvalResult >> inspectionASTContext: aContext [

	aContext active: self astNodes isNotEmpty
]

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeEvalResult >> inspectionIR: aBuilder [

	<inspectorPresentationOrder: 10 title: 'LLVM IR'>
	| code |
	code := LLVMIRTextStyler newIRCodePresenterOn: aBuilder.
	code text: (LLVMIRTextStyler style: self irString).
	^ code
]

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeEvalResult >> inspectionMandelbrotForm: aBuilder [

	<inspectorPresentationOrder: 15 title: 'Fractal Canvas'>
	renderedForm ifNil: [ ^ nil ].
	^ aBuilder newImage
		  autoScale: true;
		  image: renderedForm;
		  yourself
]

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeEvalResult >> inspectionMandelbrotFormContext: aContext [

	aContext active: renderedForm notNil
]

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeEvalResult >> inspectionOutput: aBuilder [

	<inspectorPresentationOrder: 20 title: 'Eval Summary & Output'>
	^ aBuilder newCode
		  withoutSyntaxHighlight;
		  beNotEditable;
		  beNotWrapWord;
		  text: (self summaryReportWithPalette: nil);
		  yourself
]
