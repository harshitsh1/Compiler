%{
#include <ctype.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include "y.tab.h"
%}
ws                [ \t\n\r]+
id                [a-zA-Z_][a-zA-Z0-9_]*
fltconst        ([0-9]+\.[0-9]*|\.[0-9]+)([eE][+-]?[0-9]+)?
intconst        [0-9]+
newline         [\n]
int             int
long            long
float           float
double          double
struct          struct

%%
{ws}    { }
{struct}                                    {return STRUCT; }
{long}{ws}{int}                             { return LNG; }
{long}                                      { return LNG; }
{int}                                       { return INT; }
{float}                                     { return FLT; }
{double}                                    { return DBL; }
,                                           { return yytext[0]; }
;                                           { return yytext[0]; }
\*                                          { return yytext[0]; }
\[                                          { return yytext[0]; }
\]                                          { return yytext[0]; }
\}                                         { return yytext[0]; }
\{                                          { return yytext[0]; }
\.                                          { return yytext[0]; }
"+"                                          { return yytext[0]; }
"-"                                          { return yytext[0]; }
"="                                          { return yytext[0]; }
"%"                                         { return yytext[0]; }
"/"                                         { return yytext[0]; }
"("                                        { return yytext[0]; }
")"                                        { return yytext[0]; }

{fltconst}              { yylval.ival = atoi(yytext); return FLTCONST; } 
{intconst}              { yylval.ival = atoi(yytext); return INTCONST; } 


{id}                                        { yylval.sval = strdup(yytext); return ID; }   
.                    {   fprintf(stderr, "Lex warning: invalid character '%s' !! Ignored !! \n", yytext);
                        }
%%
int yywrap(){
    return 1;
}