EMACS ?= emacs
EMACS_BATCH = $(EMACS) -Q --batch -L .

.PHONY: all help build test lint clean

all: help

help:
	@printf '%s\n' 'make build  Byte-compile the package with warnings treated as errors' \
		'make test   Build and run the ERT suite' \
		'make lint   Check package documentation' \
		'make clean  Remove the compiled package'

build:
	$(EMACS_BATCH) --eval '(setq byte-compile-error-on-warn t)' \
		-f batch-byte-compile bimove.el

test: build
	$(EMACS_BATCH) -l bimove-tests.el -f ert-run-tests-batch-and-exit

lint:
	$(EMACS_BATCH) -l cl-lib -l checkdoc --eval \
		'(cl-letf (((symbol-function (quote checkdoc-error)) (lambda (_position message) (error "%s" message)))) (checkdoc-file "bimove.el"))'

clean:
	$(RM) bimove.elc
