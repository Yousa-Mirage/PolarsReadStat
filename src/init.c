
// clang-format sorts includes unless SortIncludes: Never. However, the ordering
// does matter here. So, we need to disable clang-format for safety.

// clang-format off
#include <stdint.h>
#include <Rinternals.h>
#include <R_ext/Parse.h>
// clang-format on

#include "rust/api.h"

static uintptr_t TAGGED_POINTER_MASK = (uintptr_t)1;

SEXP handle_result(SEXP res_) {
    uintptr_t res = (uintptr_t)res_;

    // An error is indicated by tag.
    if ((res & TAGGED_POINTER_MASK) == 1) {
        // Remove tag
        SEXP res_aligned = (SEXP)(res & ~TAGGED_POINTER_MASK);

        // Currently, there are two types of error cases:
        //
        //   1. Error from Rust code
        //   2. Error from R's C API, which is caught by R_UnwindProtect()
        //
        if (TYPEOF(res_aligned) == CHARSXP) {
            // In case 1, the result is an error message that can be passed to
            // Rf_errorcall() directly.
            Rf_errorcall(R_NilValue, "%s", CHAR(res_aligned));
        } else {
            // In case 2, the result is the token to restart the
            // cleanup process on R's side.
            R_ContinueUnwind(res_aligned);
        }
    }

    return (SEXP)res;
}

SEXP savvy_readstat_encoding_name__impl(SEXP c_arg__label) {
    SEXP res = savvy_readstat_encoding_name__ffi(c_arg__label);
    return handle_result(res);
}

SEXP savvy_readstat_metadata__impl(SEXP c_arg__path, SEXP c_arg__format, SEXP c_arg__catalog_file, SEXP c_arg__encoding) {
    SEXP res = savvy_readstat_metadata__ffi(c_arg__path, c_arg__format, c_arg__catalog_file, c_arg__encoding);
    return handle_result(res);
}

SEXP savvy_readstat_to_arrow_stream__impl(SEXP c_arg__stream_addr, SEXP c_arg__path, SEXP c_arg__format, SEXP c_arg__options, SEXP c_arg__warnings) {
    SEXP res = savvy_readstat_to_arrow_stream__ffi(c_arg__stream_addr, c_arg__path, c_arg__format, c_arg__options, c_arg__warnings);
    return handle_result(res);
}

SEXP savvy_ReadWarnings_new__impl(void) {
    SEXP res = savvy_ReadWarnings_new__ffi();
    return handle_result(res);
}

SEXP savvy_ReadWarnings_take__impl(SEXP self__) {
    SEXP res = savvy_ReadWarnings_take__ffi(self__);
    return handle_result(res);
}


static const R_CallMethodDef CallEntries[] = {
    {"savvy_readstat_encoding_name__impl", (DL_FUNC) &savvy_readstat_encoding_name__impl, 1},
    {"savvy_readstat_metadata__impl", (DL_FUNC) &savvy_readstat_metadata__impl, 4},
    {"savvy_readstat_to_arrow_stream__impl", (DL_FUNC) &savvy_readstat_to_arrow_stream__impl, 5},
    {"savvy_ReadWarnings_new__impl", (DL_FUNC) &savvy_ReadWarnings_new__impl, 0},
    {"savvy_ReadWarnings_take__impl", (DL_FUNC) &savvy_ReadWarnings_take__impl, 1},
    {NULL, NULL, 0}
};

void R_init_polarsreadstat(DllInfo *dll) {
    R_registerRoutines(dll, NULL, CallEntries, NULL, NULL);
    R_useDynamicSymbols(dll, FALSE);

    // Functions for initialization, if any.

}
