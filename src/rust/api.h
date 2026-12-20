SEXP savvy_readstat_encoding_name__ffi(SEXP c_arg__label);
SEXP savvy_readstat_metadata__ffi(SEXP c_arg__path, SEXP c_arg__format, SEXP c_arg__catalog_file, SEXP c_arg__encoding);
SEXP savvy_readstat_to_arrow_stream__ffi(SEXP c_arg__stream_addr, SEXP c_arg__path, SEXP c_arg__format, SEXP c_arg__options, SEXP c_arg__warnings);

// methods and associated functions for ReadWarnings
SEXP savvy_ReadWarnings_new__ffi(void);
SEXP savvy_ReadWarnings_take__ffi(SEXP self__);
