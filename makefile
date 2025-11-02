
LEX     = lex
YACC    = yacc
CC      = gcc

CFLAGS  = -g -Wall

BASE    = basiccodegen

all: compile

compile:
	$(YACC) -d $(BASE).y
	$(LEX) $(BASE).l
	$(CC) $(CFLAGS) y.tab.c lex.yy.c 

run: compile
	./a.out decl.c

clean:
	rm -f y.tab.c y.tab.h lex.yy.c ./a.out
