# the corrupt row length warning names the row

    Code
      df <- read_sas(path)
    Condition
      Warning in `read_sas()`:
      1 compressed row of 'corrupt.sas7bdat' records a length longer than a row.
      i It was read as SAS reads such rows, up to the end of the row, but its values may be wrong.
      i In row 2 of the file.

# the corrupt row length warning lists only the first five rows

    Code
      df <- read_sas(path)
    Condition
      Warning in `read_sas()`:
      10 compressed rows of 'corrupt.sas7bdat' record a length longer than a row.
      i They were read as SAS reads such rows, up to the end of the row, but their values may be wrong.
      i In rows 1, 2, 3, 4, 5, and 5 more of the file.

# rows worked around before a read fails are warned about before the error

    Code
      read_sas(path)
    Condition
      Warning in `read_sas()`:
      1 compressed row of 'corrupt.sas7bdat' records a length longer than a row.
      i It was read as SAS reads such rows, up to the end of the row, but its values may be wrong.
      i In row 2 of the file.
      Error in `read_sas()`:
      ! Can't read 'corrupt.sas7bdat'.
      Caused by error:
      ! Decompression failed: compressed row length 12860 exceeds the row length 809, and the row's data decodes to only 0 bytes

