%{
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

int yylex(void);
extern FILE* yyin;
void yyerror(const char *s);

#define MAX_TYPE_ENTRIES 1000
#define MAX_SCOPES 100
#define MAX_ENTRIES_PER_SCOPE 1000

#define CAT_PRIMITIVE 0
#define CAT_ARRAY 1
#define CAT_STRUCT 2


// Address categories for expressions
#define INTCONST_CAT 0
#define FLTCONST_CAT 1
#define TEMP_CAT 2
#define OFFSET_CAT 3
#define TOFFSET_CAT 4


typedef struct {
	char label[128];
	int category;
	int dimension;
	int ref_index;
	int size_bytes;
} TDesc;

TDesc TypeTable[MAX_TYPE_ENTRIES];
int TT_next_index = 0;

typedef struct {
	char identifier[128];
	int type_index;
	int byte_offset;
} STEntry;

STEntry ScopeTable[MAX_SCOPES][MAX_ENTRIES_PER_SCOPE];
int ST_entry_count[MAX_SCOPES]; 	
int ST_current_size[MAX_SCOPES]; 	
int ScopeCount = 1; 	
int current_scope = 0;
int temp_count = 0;

struct TypeContext {
	int tc_base_type_idx;
	int tc_size;
	int tc_indirection_level; 
	int tc_scope_id;
};

typedef struct Addr{
	int cat; 	
	int type;
	union {
		int ival;
		double fval;
		int temp;
		int offset;
		int toffset;
	} val;
} Addr;

void initialize_type_system(void);
int register_primitive(const char *label, int size_bytes);
int create_array_type(int dimension, int element_type_idx);
int define_struct_type(const char* struct_label, int scope_id);
void printTypeTable(void);
void printSymbolTable(void);
int search_scope_for_symbol(const char *identifier, int scope_id);
int find_struct_definition(const char *label);
void insert_symbol_in_scope(const char *identifier, int type_idx, int scope_id);
int pad_to_four_bytes(int size);
struct TypeContext *new_type_context(int base_idx);
void destroy_type_context(struct TypeContext *tc);
void type_description_recursive(int idx, char *buffer, int buffer_size);


Addr *makeAddr(int cat, int type);
void freeAddr(Addr *a);
const char* typeToStr(int type);
int widenType(int t1, int t2);
Addr *convertType(Addr *src, int destType);
Addr *genBinaryOp(Addr *a1, Addr *a2, char op);
void genStore(Addr *lval, Addr *rval);
Addr *loadToTemp(Addr *a);

%}

%union{
	int ival;
	double fval;
	char *sval;
	struct TypeContext *tcval;
	struct Addr *aval;
}

%token <sval> ID
%token <ival> INTCONST
%token <fval> FLTCONST

%token STRUCT LNG INT FLT DBL
%type <tcval> T_Base T_Chain T_Deref T_Dim Type_Define Type_Use
%type <ival> BASIC DIMS Table_Init Table_Inherit Table_Pass Table_New Width_Calc N5
%type <aval> EXPR TERM FACTOR ITEM SMPLITEM AREF

%left '+' '-'
%left '*' '/' '%'

%start PROG

%%

PROG: 	Table_Init DECLIST STMLIST 	{ 
			printf("+++ All declarations read\n\n"); 
		}
	;

Table_Init 	: 	/* Marker to set initial scope to 0 (main) */
		{
			$$ = 0;
		}
	;

DECLIST:
		DECLIST Table_Pass DECL 	 
		{
			
		}
		
	| 	Table_Inherit DECL 	 
		{
			
		}
		
	;

Table_Inherit 	: 
		{
			$$ = $<ival>0; 	
		}
	;

Table_Pass 	: 	
		{
			$$ = $<ival>-1; 	 
		}
	;

DECL:
		BASIC T_Base VARLIST ';' 
		{
			destroy_type_context($2);
		}
	| 	STRUCT ID '{' Table_New DECLIST Width_Calc '}' 	';' 	 
		{
			int struct_idx = find_struct_definition($2);
			if (struct_idx != -1)
				TypeTable[struct_idx].size_bytes = $6; 	

			free($2);
		}
	| 	STRUCT ID '{' Table_New DECLIST Width_Calc '}' Type_Define VARLIST ';' 	
		{
			int struct_idx = find_struct_definition($2);
			if (struct_idx != -1)
				TypeTable[struct_idx].size_bytes = $6; 	
			destroy_type_context($8);
			free($2);
		}
	| 	STRUCT ID Type_Use VARLIST ';' 	
		{ 
			destroy_type_context($3);
			free($2);
		}
	;

Table_New 	: 	
		{
			$$ = ScopeCount++; 
			define_struct_type($<sval>-1, $$);

			ST_entry_count[$$] = 0;
			ST_current_size[$$] = 0;
		}
	;

Width_Calc 	: 	
		{
			$$ = ST_current_size[$<ival>-1]; 	 
			$$ = pad_to_four_bytes($$); 	 
			int struct_type = find_struct_definition($<sval>-3);
			if(struct_type != -1)
			TypeTable[struct_type].size_bytes = $$;
		}
	;

Type_Define 	: 
		{
			char *struct_label = $<sval>-5; 	 
			int struct_idx = find_struct_definition(struct_label);
			if (struct_idx == -1) {
				fprintf(stderr, "Error: Undefined struct '%s'\n", struct_label);
				exit(1);
			}
			$$ = new_type_context(struct_idx);
			$$->tc_base_type_idx = struct_idx;
			$$->tc_scope_id = $<ival>-7;
			$$->tc_size = TypeTable[struct_idx].size_bytes;
			$$->tc_indirection_level = 0;
		}
	;

Type_Use 	: 	
		{
			char *struct_label = $<sval>0; 	
			int struct_idx = find_struct_definition(struct_label);
			if (struct_idx == -1) {
				fprintf(stderr, "Error: Undefined struct '%s'\n", struct_label);
				exit(1);
			}
			$$ = new_type_context(struct_idx);
			$$->tc_base_type_idx = struct_idx;
			$$->tc_scope_id = $<ival>-2;
			$$->tc_size = TypeTable[struct_idx].size_bytes;
			$$->tc_indirection_level = 0;
		}
	;

BASIC:
	  INT 	{ $$ = 0; }
	| LNG 	{ $$ = 1; }
	| FLT 	{ $$ = 2; }
	| DBL 	{ $$ = 3; }
	;

VARLIST:
		VAR
	| 	VARLIST ',' T_Chain VAR
	;

T_Base 	: 
		{
			$$ = new_type_context($<ival>0); 
			$$->tc_scope_id = $<ival>-1;
		}
	;

T_Chain 	: 	
		{
			$$ = $<tcval>-2; 
		}
	;

T_Deref 	: 	
		{
			$$ = $<tcval>-1; 	 
			$$->tc_indirection_level = $<ival>-1; 	 
		}
	;

T_Dim 	: 	
		{
			$$ = $<tcval>-3; 
		}
	;

VAR:
	ID T_Deref DIMS
	{
		struct TypeContext *context = $2;
		int base_type = context->tc_base_type_idx;
		int scope_id = context->tc_scope_id;
		int final_type = base_type;

		

		if ($3 != -1) {
			final_type = $3;
		}
		insert_symbol_in_scope($1, final_type, scope_id);
		free($1);
	}
	;


DIMS:
		
		{ 	
			$$ = -1; 
		}
	| 	'[' INTCONST ']' T_Dim DIMS
		{
			int reftype_idx;
			if ($5 == -1) {
				struct TypeContext *tc = $4;
				
				reftype_idx = tc->tc_base_type_idx;
				
			} else {
				reftype_idx = $5;
			}
			$$ = create_array_type($2, reftype_idx);
		}
	;


STMLIST:
		STMLIST STMT
	| 	/* empty */
	;

STMT:
		ASGN
	;

ASGN:
		ITEM '=' EXPR ';'
		{
			genStore($1, $3);
			freeAddr($1);
			freeAddr($3);
		}
	;

EXPR:
		EXPR '+' TERM
		{
			$$ = genBinaryOp($1, $3, '+');
			freeAddr($1);
			freeAddr($3);
		}
	| 	EXPR '-' TERM
		{
			$$ = genBinaryOp($1, $3, '-');
			freeAddr($1);
			freeAddr($3);
		}
	| 	TERM
		{
			$$ = $1;
		}
	;

TERM:
		TERM '*' FACTOR
		{
			$$ = genBinaryOp($1, $3, '*');
			freeAddr($1);
			freeAddr($3);
		}
	| 	TERM '/' FACTOR
		{
			$$ = genBinaryOp($1, $3, '/');
			freeAddr($1);
			freeAddr($3);
		}
	| 	TERM '%' FACTOR
		{
			$$ = genBinaryOp($1, $3, '%');
			freeAddr($1);
			freeAddr($3);
		}
	| 	FACTOR
		{
			$$ = $1;
		}
	;

FACTOR:
		INTCONST
		{
			$$ = makeAddr(INTCONST_CAT, 0); // int type
			$$->val.ival = $1;
		}
	| 	FLTCONST
		{
			$$ = makeAddr(FLTCONST_CAT, 3); // double type
			$$->val.fval = $1;
		}
	| 	ITEM
		{
			$$ = $1;
		}
	| 	'(' EXPR ')'
		{
			$$ = $2;
		}
	;

ITEM:
		SMPLITEM
		{
			$$ = $1;
		}
	| 	ITEM '.' N5 SMPLITEM
		{
			Addr *item = $1;
			Addr *smpl = $4;
			
			Addr *result = makeAddr(TOFFSET_CAT, smpl->type);
			result->val.toffset = ++temp_count;
			
			if (item->cat == OFFSET_CAT) {
				printf("[int] t%d = %d + %d\n", result->val.toffset, item->val.offset, smpl->val.offset);
			} else {
				printf("[int] t%d = t%d + %d\n", result->val.toffset, item->val.toffset, smpl->val.offset);
			}
			
			freeAddr(item);
			freeAddr(smpl);
			$$ = result;
		}
	;

N5:
		{
			Addr *item = $<aval>-1;
			if (TypeTable[item->type].category != CAT_STRUCT) {
				fprintf(stderr, "*** Error: '.' applied to non-struct type\n");
				exit(1);
			}
			$$ = TypeTable[item->type].ref_index;
			current_scope = $$;
		}
	;

SMPLITEM:
		ID
		{
			int idx = search_scope_for_symbol($1, current_scope);
			if (idx == -1) {
				fprintf(stderr, "*** Error: Undefined variable '%s'\n", $1);
				exit(1);
			}
			
			int offset = ScopeTable[current_scope][idx].byte_offset;
			int type = ScopeTable[current_scope][idx].type_index;
			
			$$ = makeAddr(OFFSET_CAT, type);
			$$->val.offset = offset;
			
			current_scope = 0;
			free($1);
		}
	| 	AREF
		{
			$$ = $1;
			current_scope = 0;
		}
	;

AREF:
		AREF '[' EXPR ']'
		{
			Addr *arr = $1;
			Addr *idx = $3;
			
			if (TypeTable[arr->type].category != CAT_ARRAY) {
				fprintf(stderr, "*** Error: Indexing non-array type\n");
				exit(1);
			}
			
			int elem_type = TypeTable[arr->type].ref_index;
			int elem_width = TypeTable[elem_type].size_bytes;
			
			Addr *idx_temp = loadToTemp(idx);
			
			int t1 = ++temp_count;
			printf("[int] t%d = %d * ", t1, elem_width);
			if (idx_temp->cat == TEMP_CAT) {
				printf("t%d\n", idx_temp->val.temp);
			} else {
				printf("t%d\n", idx_temp->val.toffset);
			}
			
			Addr *result = makeAddr(TOFFSET_CAT, elem_type);
			result->val.toffset = ++temp_count;
			
			if (arr->cat == OFFSET_CAT) {
				printf("[int] t%d = %d + t%d\n", result->val.toffset, arr->val.offset, t1);
			} else {
				printf("[int] t%d = t%d + t%d\n", result->val.toffset, arr->val.toffset, t1);
			}
			
			freeAddr(arr);
			freeAddr(idx);
            // Must free the temporary if it was newly created by loadToTemp (i.e., not the original 'idx' temporary)
			if (idx_temp != idx) freeAddr(idx_temp); 
			$$ = result;
		}
	| 	ID '[' EXPR ']'
		{
			int idx = search_scope_for_symbol($1, current_scope);
			if (idx == -1) {
				fprintf(stderr, "*** Error: Undefined variable '%s'\n", $1);
				exit(1);
			}
			
			int offset = ScopeTable[current_scope][idx].byte_offset;
			int type = ScopeTable[current_scope][idx].type_index;
			
			if (TypeTable[type].category != CAT_ARRAY) {
				fprintf(stderr, "*** Error: Indexing non-array type\n");
				exit(1);
			}
			
			int elem_type = TypeTable[type].ref_index;
			int elem_width = TypeTable[elem_type].size_bytes;
			
			Addr *idx_addr = $3;
			Addr *idx_temp = loadToTemp(idx_addr);
			
			int t1 = ++temp_count;
			printf("[int] t%d = %d * ", t1, elem_width);
			if (idx_temp->cat == TEMP_CAT) {
				printf("t%d\n", idx_temp->val.temp);
			} else {
				printf("t%d\n", idx_temp->val.toffset);
			}
			
			Addr *result = makeAddr(TOFFSET_CAT, elem_type);
			result->val.toffset = ++temp_count;
			printf("[int] t%d = %d + t%d\n", result->val.toffset, offset, t1);
			
			freeAddr(idx_addr);
			if (idx_temp != idx_addr) freeAddr(idx_temp);
			free($1);
			$$ = result;
		}
	;


%%

void yyerror(const char *s) {
	fprintf(stderr, "Parse error: %s\n", s);

}


Addr *makeAddr(int cat, int type) {
	Addr *a = (Addr*)malloc(sizeof(Addr));
	if (!a) { perror("malloc"); exit(1); }
	a->cat = cat;
	a->type = type;
	return a;
}
void freeAddr(Addr *a) {
    if (!a) return;
    
    
    if (a->cat == TEMP_CAT || a->cat == INTCONST_CAT || a->cat == FLTCONST_CAT) {
        free(a);
    } 

}

const char* typeToStr(int type) {
	if (type == 0) return "int";
	if (type == 1) return "lng";
	if (type == 2) return "flt";
	if (type == 3) return "dbl";
	return "???";
}

int widenType(int t1, int t2) {
	// int=0, long=1, float=2, double=3
	// int -> long -> double, float -> double
	if (t1 == 3 || t2 == 3) return 3;
	if ((t1 == 2 && t2 == 1) || (t1 == 1 && t2 == 2)) return 2;
	if (t1 == 2 || t2 == 2) return 2;
	if (t1 == 1 || t2 == 1) return 1;
	return 0;
}

Addr *convertType(Addr *src, int destType) {
	if (src->type == destType) return src;
	
	Addr *result = makeAddr(TEMP_CAT, destType);
	result->val.temp = ++temp_count;
	
	printf("[%s] t%d = (%s2%s)", typeToStr(destType), result->val.temp,
			   typeToStr(src->type), typeToStr(destType));
	
	if (src->cat == INTCONST_CAT) {
		printf("%d\n", src->val.ival);
	} else if (src->cat == FLTCONST_CAT) {
		printf("%.16f\n", src->val.fval);
	} else if (src->cat == TEMP_CAT) {
		printf("t%d\n", src->val.temp);
	} else {
		printf("t%d\n", src->val.toffset);
	}
	
	return result;
}

Addr *loadToTemp(Addr *a) {
	if (a->cat == TEMP_CAT) return a;
	
	if (a->cat == INTCONST_CAT || a->cat == FLTCONST_CAT) {
		Addr *result = makeAddr(TEMP_CAT, a->type);
		result->val.temp = ++temp_count;
		
		printf("[%s] t%d = ", typeToStr(a->type), result->val.temp);
		if (a->cat == INTCONST_CAT) {
			printf("%d\n", a->val.ival);
		} else {
			printf("%.16f\n", a->val.fval);
		}
		return result;
	}

	if (TypeTable[a->type].category != CAT_PRIMITIVE) {
		fprintf(stderr, "*** Error: Cannot load non-numeric type\n");
		exit(1);
	}
	
	Addr *result = makeAddr(TEMP_CAT, a->type);
	result->val.temp = ++temp_count;
	
	printf("[%s] t%d = ", typeToStr(a->type), result->val.temp);
	
	if (a->cat == OFFSET_CAT) {
		printf("MEM(%d,%d)\n", a->val.offset, TypeTable[a->type].size_bytes);
	} else if (a->cat == TOFFSET_CAT) {
		printf("MEM(t%d,%d)\n", a->val.toffset, TypeTable[a->type].size_bytes);
	}
	
	return result;
}


Addr *genBinaryOp(Addr *a1, Addr *a2, char op) {
	Addr *t1 = a1;
	Addr *t2 = a2;

    int free_t1 = 0;
    int free_t2 = 0;
    Addr *conv; 

	if (t1->cat != TEMP_CAT) { 
        t1 = loadToTemp(a1); 
        free_t1 = 1; 
    }
	if (t2->cat != TEMP_CAT) { 
        t2 = loadToTemp(a2); 
        free_t2 = 1; 
    }
	
	int resultType = widenType(t1->type, t2->type);
	
	if (t1->type != resultType) {
		conv = convertType(t1, resultType);
		if (free_t1) freeAddr(t1); 
		t1 = conv;
		free_t1 = 1; 
	}

	if (t2->type != resultType) {
		conv = convertType(t2, resultType);
		if (free_t2) freeAddr(t2); 
		t2 = conv;
		free_t2 = 1; 
	}
	
	Addr *result = makeAddr(TEMP_CAT, resultType);
	result->val.temp = ++temp_count;
	
	printf("[%s] t%d = t%d %c t%d\n", typeToStr(resultType),
			   result->val.temp, t1->val.temp, op, t2->val.temp);
	
	if (free_t1) freeAddr(t1);
	if (free_t2) freeAddr(t2);
	
	return result;
}


void genStore(Addr *lval, Addr *rval) {
	if (TypeTable[lval->type].category != CAT_PRIMITIVE) {
		fprintf(stderr, "*** Error: invalid type of l-value\n");
		return;
	}
	
	Addr *rtemp = loadToTemp(rval);
	
	if (rtemp->type != lval->type) {
		Addr *conv = convertType(rtemp, lval->type);
        if (rtemp != rval) freeAddr(rtemp); 
		rtemp = conv;
	}
	
	printf("[%s] ", typeToStr(lval->type));
	
	if (lval->cat == OFFSET_CAT) {
		printf("MEM(%d,%d)", lval->val.offset, TypeTable[lval->type].size_bytes);
	} else {
		printf("MEM(t%d,%d)", lval->val.toffset, TypeTable[lval->type].size_bytes);
	}
	
	printf(" = t%d\n", rtemp->val.temp);
	
	if (rtemp != rval) freeAddr(rtemp);
}


struct TypeContext *new_type_context(int base_idx) {
	struct TypeContext *tc = (struct TypeContext*)malloc(sizeof(struct TypeContext));
	if (!tc) { perror("malloc"); exit(1); }
	tc->tc_base_type_idx = base_idx;
	tc->tc_size = (base_idx >= 0 && base_idx < TT_next_index) ? TypeTable[base_idx].size_bytes : 0;
	tc->tc_indirection_level = 0;
	tc->tc_scope_id = 0;
	return tc;
}

void destroy_type_context(struct TypeContext *tc) {
	if (tc) free(tc);
}

void initialize_type_system(void) {
	TT_next_index = 0;
	ST_entry_count[0] = 0;
	ST_current_size[0] = 0;
	
	register_primitive("int", 4);
	register_primitive("long", 8);
	
	register_primitive("float", 4);
	register_primitive("double", 8);
}

int register_primitive(const char *label, int size) {
	if (TT_next_index >= MAX_TYPE_ENTRIES) { fprintf(stderr,"Type table overflow\n"); exit(1); }
	TypeTable[TT_next_index].category = CAT_PRIMITIVE;
	TypeTable[TT_next_index].dimension = 0;
	TypeTable[TT_next_index].ref_index = -1;
	TypeTable[TT_next_index].size_bytes = size;
	strncpy(TypeTable[TT_next_index].label, label, sizeof(TypeTable[TT_next_index].label)-1);
	TypeTable[TT_next_index].label[sizeof(TypeTable[TT_next_index].label)-1] = '\0';
	return TT_next_index++;
}


int create_array_type(int dimension, int element_type_idx) {
	for (int i = 0; i < TT_next_index; ++i) {
		if (TypeTable[i].category == CAT_ARRAY && TypeTable[i].dimension == dimension && TypeTable[i].ref_index == element_type_idx) {
			return i;
		}
	}
	if (TT_next_index >= MAX_TYPE_ENTRIES) { fprintf(stderr,"Type table overflow\n"); exit(1); }
	TypeTable[TT_next_index].category = CAT_ARRAY;
	TypeTable[TT_next_index].dimension = dimension;
	TypeTable[TT_next_index].ref_index = element_type_idx;
	long long total_size = (long long)dimension * (long long)TypeTable[element_type_idx].size_bytes;
	TypeTable[TT_next_index].size_bytes = (int)total_size;
	char inner[256];
	type_description_recursive(element_type_idx, inner, sizeof(inner));
	snprintf(TypeTable[TT_next_index].label, sizeof(TypeTable[TT_next_index].label), "array(%d,%s)", dimension, inner);
	return TT_next_index++;
}

int define_struct_type(const char* struct_label, int scope_id) {
	
	for (int i = 0; i < TT_next_index; ++i) {
		if (TypeTable[i].category == CAT_STRUCT) {
			char expected[128];
			snprintf(expected, sizeof(expected), "struct %s", struct_label);
			if (strcmp(TypeTable[i].label, expected) == 0) {
				return i; 	
			}
		}
	}
	
	if (TT_next_index >= MAX_TYPE_ENTRIES) { fprintf(stderr,"Type table overflow\n"); exit(1); }
	TypeTable[TT_next_index].category = CAT_STRUCT;
	TypeTable[TT_next_index].ref_index = scope_id;
	TypeTable[TT_next_index].dimension = 0;
	TypeTable[TT_next_index].size_bytes = 0; 	 
snprintf(TypeTable[TT_next_index].label, sizeof(TypeTable[TT_next_index].label), "struct %s", struct_label);
	return TT_next_index++;
}

int find_struct_definition(const char *label) {
	for (int i = 0; i < TT_next_index; ++i) {
		if (TypeTable[i].category == CAT_STRUCT) {
			char expected[128];
			snprintf(expected, sizeof(expected), "struct %s", label);
			if (strcmp(TypeTable[i].label, expected) == 0) {
				return i;
			}
		}
	}
	return -1;
}

int search_scope_for_symbol(const char *identifier, int scope_id) {
	for (int i = 0; i < ST_entry_count[scope_id]; ++i) {
		if (strcmp(ScopeTable[scope_id][i].identifier, identifier) == 0) {
			return i; 
		}
	}
	return -1;
}

void insert_symbol_in_scope(const char *identifier, int type_idx, int scope_id) {
	if (search_scope_for_symbol(identifier, scope_id) != -1) {
		fprintf(stderr, "Error: Redeclaration of variable '%s' in scope %d\n", identifier, scope_id);
		return; 
	}

	if (ST_entry_count[scope_id] >= MAX_ENTRIES_PER_SCOPE) { 
		fprintf(stderr,"Symbol table overflow\n"); 
		exit(1); 
	}
	
	int offset_aligned = pad_to_four_bytes(ST_current_size[scope_id]);
	
	strncpy(ScopeTable[scope_id][ST_entry_count[scope_id]].identifier, identifier, 127);
	ScopeTable[scope_id][ST_entry_count[scope_id]].identifier[127] = '\0';
	ScopeTable[scope_id][ST_entry_count[scope_id]].type_index = type_idx;
	ScopeTable[scope_id][ST_entry_count[scope_id]].byte_offset = offset_aligned;
	
	ST_entry_count[scope_id]++;
	ST_current_size[scope_id] = offset_aligned + TypeTable[type_idx].size_bytes;

}

int pad_to_four_bytes(int size) {
	if (size % 4 == 0) return size;
	return size + (4 - (size % 4));
}

void type_description_recursive(int idx, char *buffer, int buffer_size) {
	if (idx < 0 || idx >= TT_next_index) { snprintf(buffer, buffer_size, "??"); return; }
	if (TypeTable[idx].category == CAT_PRIMITIVE) {
		snprintf(buffer, buffer_size, "%s", TypeTable[idx].label);
	
	} else if (TypeTable[idx].category == CAT_ARRAY) {
		char inner[256];
		type_description_recursive(TypeTable[idx].ref_index, inner, sizeof(inner));
		snprintf(buffer, buffer_size, "array(%d,%s)", TypeTable[idx].dimension, inner);
	} else if (TypeTable[idx].category == CAT_STRUCT) {
		snprintf(buffer, buffer_size, "%s [st = %d]", TypeTable[idx].label, TypeTable[idx].ref_index);
	} else {
		snprintf(buffer, buffer_size, "unknown");
	}
}

void printTypeTable(void) {
	printf("+++ %d types\n", TT_next_index);
	for (int i = 0; i < TT_next_index; ++i) {
		char des[512];
		type_description_recursive(i, des, sizeof(des));
		printf(" 	Type %3d: %8d 	 %s\n", i, TypeTable[i].size_bytes, des);
	}
	printf("\n");
}
void printSymbolTable(void) {
	for (int s = 0; s < ScopeCount; ++s) {
		if (ST_entry_count[s] == 0 && s != 0) continue;
		
		// Determine scope name
		char scope_name[128] = "unknown";
		if (s == 0) {
			strcpy(scope_name, "main");
		} else {
			for (int i = 0; i < TT_next_index; ++i) {
				if (TypeTable[i].category == CAT_STRUCT && TypeTable[i].ref_index == s) {
					strcpy(scope_name, TypeTable[i].label);
					break;
				}
			}
		}

		printf("+++ Symbol table %d [%s]\n", s, scope_name);

		for (int i = 0; i < ST_entry_count[s]; ++i) {
			char des[512];
			type_description_recursive(ScopeTable[s][i].type_index, des, sizeof(des));
			
			int start = ScopeTable[s][i].byte_offset;
			int width = TypeTable[ScopeTable[s][i].type_index].size_bytes;
			int end = start + (width > 0 ? width - 1 : 0);

			printf("\t%-8s\t%5d - %-d\t 	 type = %d = %s\n",
					   ScopeTable[s][i].identifier, start, end,
					   ScopeTable[s][i].type_index, des);
		}

		printf(" 	Total width = %d\n", pad_to_four_bytes(ST_current_size[s]));
	}
}

int main(int argc, char **argv) {
	if (argc > 1) {
		FILE *f = fopen(argv[1], "r");
		if (!f) { perror("fopen"); return 1; }
		yyin = f;
	}
	initialize_type_system();
	
	if (yyparse() == 0) {
		printTypeTable();
		printSymbolTable();
	} else {
		fprintf(stderr, "Parsing failed\n");
	}

	return 0;
}