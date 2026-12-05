# metadata has the same shape for every format

    Code
      str(unclass(read_readstat_metadata(fixture("spss", "sample.sav"))))
    Output
      List of 9
       $ format        : chr "spss"
       $ n_rows        : num 5
       $ label         : chr NA
       $ encoding      : chr "windows-1252"
       $ variables     :'data.frame':	7 obs. of  7 variables:
        ..$ name         : chr [1:7] "mychar" "mynum" "mydate" "dtime" ...
        ..$ label        : chr [1:7] "character" "numeric" "date" "datetime" ...
        ..$ format       : chr [1:7] "A1" "F8.2" "EDATE10" "DATETIME20" ...
        ..$ type         : chr [1:7] "character" "numeric" "numeric" "numeric" ...
        ..$ measure      : chr [1:7] "nominal" "scale" "scale" "scale" ...
        ..$ display_width: int [1:7] 9 8 8 14 8 8 8
        ..$ alignment    : chr [1:7] "left" "right" "right" "right" ...
       $ value_labels  :List of 2
        ..$ mylabl: Named num [1:2] 1 2
        .. ..- attr(*, "names")= chr [1:2] "Male" "Female"
        ..$ myord : Named num [1:3] 1 2 3
        .. ..- attr(*, "names")= chr [1:3] "low" "medium" "high"
       $ missing_labels: Named list()
       $ na_values     : Named list()
       $ na_range      : Named list()
    Code
      str(unclass(read_readstat_metadata(fixture("stata", "missing_test.dta"))))
    Output
      List of 9
       $ format        : chr "stata"
       $ n_rows        : num 1
       $ label         : chr NA
       $ encoding      : chr "windows-1252"
       $ variables     :'data.frame':	9 obs. of  7 variables:
        ..$ name         : chr [1:9] "var1" "var2" "var3" "var4" ...
        ..$ label        : chr [1:9] NA NA NA NA ...
        ..$ format       : chr [1:9] "%9.0g" "%9.0g" "%9.0g" "%9.0g" ...
        ..$ type         : chr [1:9] "numeric" "numeric" "numeric" "numeric" ...
        ..$ measure      : chr [1:9] NA NA NA NA ...
        ..$ display_width: int [1:9] NA NA NA NA NA NA NA NA NA
        ..$ alignment    : chr [1:9] NA NA NA NA ...
       $ value_labels  : Named list()
       $ missing_labels:List of 1
        ..$ var1: Named chr ".a"
        .. ..- attr(*, "names")= chr "missing"
       $ na_values     : Named list()
       $ na_range      : Named list()
    Code
      str(unclass(read_readstat_metadata(fixture("stata", "sample.dta"))))
    Output
      List of 9
       $ format        : chr "stata"
       $ n_rows        : num 20
       $ label         : chr NA
       $ encoding      : chr "UTF-8"
       $ variables     :'data.frame':	173 obs. of  7 variables:
        ..$ name         : chr [1:173] "col_1" "col_2" "ser_year" "col_3" ...
        ..$ label        : chr [1:173] NA "Juridisk form" "År" "Primär SNI92/SNI02" ...
        ..$ format       : chr [1:173] "%12.0g" "%8.0g" "%8.0g" "%12.0g" ...
        ..$ type         : chr [1:173] "numeric" "numeric" "numeric" "numeric" ...
        ..$ measure      : chr [1:173] NA NA NA NA ...
        ..$ display_width: int [1:173] NA NA NA NA NA NA NA NA NA NA ...
        ..$ alignment    : chr [1:173] NA NA NA NA ...
       $ value_labels  : Named list()
       $ missing_labels: Named list()
       $ na_values     : Named list()
       $ na_range      : Named list()
    Code
      str(unclass(read_readstat_metadata(fixture("sas", "xpt", "sample.xpt"))))
    Output
      List of 9
       $ format        : chr "xpt"
       $ n_rows        : num NA
       $ label         : chr NA
       $ encoding      : chr NA
       $ variables     :'data.frame':	7 obs. of  7 variables:
        ..$ name         : chr [1:7] "MYCHAR" "MYNUM" "MYDATE" "DTIME" ...
        ..$ label        : chr [1:7] NA NA NA NA ...
        ..$ format       : chr [1:7] "$1." "BEST12." "YYMMDD10." "DATETIME" ...
        ..$ type         : chr [1:7] "character" "numeric" "numeric" "numeric" ...
        ..$ measure      : chr [1:7] NA NA NA NA ...
        ..$ display_width: int [1:7] NA NA NA NA NA NA NA
        ..$ alignment    : chr [1:7] NA NA NA NA ...
       $ value_labels  : Named list()
       $ missing_labels: Named list()
       $ na_values     : Named list()
       $ na_range      : Named list()

# metadata prints its file, counts and first variables

    Code
      meta
    Output
      <readstat_metadata> SPSS file
      Rows: 5
      Encoding: windows-1252
      Variables: 7, 2 with value labels, 0 with user-defined missing values
      
       name   type      format     label    
       mychar character A1         character
       mynum  numeric   F8.2       numeric  
       mydate numeric   EDATE10    date     
       dtime  numeric   DATETIME20 datetime 
       mylabl numeric   F8.2       labeled  
       myord  numeric   F8.2       ordinal  
       mytime numeric   TIME8      time     
    Code
      print(meta, n = 3)
    Output
      <readstat_metadata> SPSS file
      Rows: 5
      Encoding: windows-1252
      Variables: 7, 2 with value labels, 0 with user-defined missing values
      
       name   type      format  label    
       mychar character A1      character
       mynum  numeric   F8.2    numeric  
       mydate numeric   EDATE10 date     
      # 4 more variables
    Code
      read_readstat_metadata(fixture("sas", "xpt", "sample.xpt"))
    Output
      <readstat_metadata> SAS transport file
      Rows: unknown
      Encoding: unknown
      Variables: 7, 0 with value labels, 0 with user-defined missing values
      
       name   type      format    label
       MYCHAR character $1.       <NA> 
       MYNUM  numeric   BEST12.   <NA> 
       MYDATE numeric   YYMMDD10. <NA> 
       DTIME  numeric   DATETIME  <NA> 
       MYLABL numeric   BEST12.   <NA> 
       MYORD  numeric   BEST12.   <NA> 
       MYTIME numeric   TIME20.3  <NA> 

