Extension { #name : 'KaleidoscopeSession' }

{ #category : '*Kaleidoscope-Spec' }
KaleidoscopeSession >> inspectionSymbols: aBuilder [

	<inspectorPresentationOrder: 10 title: 'Kaleidoscope Symbols'>
	^ KaleidoscopeWorkbenchPresenter
		  newSessionSymbolsTableOn: aBuilder
		  rows: self symbolSummaryRows
]
