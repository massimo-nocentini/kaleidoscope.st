Extension { #name : 'KaleidoscopeASTNode' }

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeASTNode >> inspectionAST: aBuilder [

	<inspectorPresentationOrder: 10 title: 'Kaleidoscope AST'>
	^ KaleidoscopeWorkbenchPresenter
		  newASTTreeTableOn: aBuilder
		  roots: { self }
]
