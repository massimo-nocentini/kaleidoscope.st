"
I am the 'Object & DWARF' notebook tab sub-presenter inside `KaleidoscopeWorkbenchPresenter`, displaying Chapter 8 relocatable object file (`.o`) format/section/symbol summaries, Chapter 9 DWARF debug section status, exported C-ABI LLVM IR, and an `Export .o` action button.
"
Class {
	#name : 'KaleidoscopeObjectTabPresenter',
	#superclass : 'SpPresenter',
	#instVars : [
		'summaryLabel',
		'exportButton',
		'summaryCode'
	],
	#category : 'Kaleidoscope-Spec',
	#package : 'Kaleidoscope-Spec'
}

{ #category : 'layout' }
KaleidoscopeObjectTabPresenter >> defaultLayout [

	| header |
	header := SpBoxLayout newLeftToRight
		          spacing: 8;
		          vAlignCenter;
		          add: summaryLabel;
		          add: exportButton expand: false;
		          yourself.
	^ SpBoxLayout newTopToBottom
		  spacing: 4;
		  add: header expand: false;
		  add: summaryCode;
		  yourself
]

{ #category : 'accessing' }
KaleidoscopeObjectTabPresenter >> exportButton [

	^ exportButton
]

{ #category : 'initialization' }
KaleidoscopeObjectTabPresenter >> initializePresenters [

	summaryLabel := self newLabel
		                label: 'Chapter 8–9 Relocatable Object (.o) & DWARF Inspector';
		                yourself.
	exportButton := self newButton
		                label: 'Export .o';
		                yourself.
	summaryCode := self newCode
		               withoutSyntaxHighlight;
		               beNotEditable;
		               beNotWrapWord;
		               text: 'Click "Compile .o" to inspect Chapter 8 relocatable object code and Chapter 9 DWARF debug info.';
		               yourself
]

{ #category : 'accessing' }
KaleidoscopeObjectTabPresenter >> summaryCode [

	^ summaryCode
]

{ #category : 'accessing' }
KaleidoscopeObjectTabPresenter >> summaryLabel [

	^ summaryLabel
]
