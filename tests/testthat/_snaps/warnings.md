# the corrupt row length warning names the row

    Code
      df <- read_sas(path)
    Condition
      Warning in `read_sas()`:
      1 compressed row of 'corrupt.sas7bdat' records a length longer than a row.
      i It was read up to the end of the row, but its values may be wrong.
      i In row 2 of the file.

# the corrupt row length warning lists only the first five rows

    Code
      df <- read_sas(path)
    Condition
      Warning in `read_sas()`:
      10 compressed rows of 'corrupt.sas7bdat' record a length longer than a row.
      i They were read up to the end of the row, but their values may be wrong.
      i In rows 1, 2, 3, 4, 5, and 5 more of the file.

# rows worked around before a read fails are warned about before the error

    Code
      read_sas(path)
    Condition
      Warning in `read_sas()`:
      1 compressed row of 'corrupt.sas7bdat' records a length longer than a row.
      i It was read up to the end of the row, but its values may be wrong.
      i In row 2 of the file.
      Error in `read_sas()`:
      ! 'corrupt.sas7bdat' is damaged, or isn't a valid SAS data file.
      i If other software can read it, please report this at <https://github.com/Yousa-Mirage/ferry/issues>, with `rlang::last_error()$detail`.

# the column text warning names the columns

    Code
      df <- read_sas("names.sas7bdat")
    Condition
      Warning in `read_sas()`:
      2 column names, formats or labels of 'names.sas7bdat' point past the file's column text.
      i They were read from the last block of column text, so they may be wrong.
      i In columns 1 and 3.

# a warning about metadata names the function called

    Code
      meta <- read_sas_metadata("names.sas7bdat")
    Condition
      Warning in `read_sas_metadata()`:
      1 column name, format or label of 'names.sas7bdat' points past the file's column text.
      i It was read from the last block of column text, so it may be wrong.
      i In column 1.

# the catalog warning names the catalog

    Code
      df <- read_sas(path, catalog_file = "formats.sas7bcat")
    Condition
      Warning in `read_sas()`:
      1 block of the SAS catalog 'formats.sas7bcat' couldn't be read in full.
      i Value labels in it may be missing, so some values may have no label.

# a SAS encoding decoded as another is warned about

    Code
      df <- read_sas("arabic.sas7bdat")
    Condition
      Warning in `read_sas()`:
      'arabic.sas7bdat' is in the SAS encoding MACARABIC (code 70), which can't be decoded exactly.
      i Its text was decoded as macintosh instead, so text other than ASCII may be wrong.

# an unknown SAS encoding is warned about

    Code
      df <- read_sas("unknown.sas7bdat")
    Condition
      Warning in `read_sas()`:
      'unknown.sas7bdat' records an unknown SAS encoding (code 99).
      i Its text was decoded as windows-1252 instead, so text other than ASCII may be wrong.

# the invalid text warning counts the values and suggests encoding for Stata

    Code
      df <- read_dta("stata/stata1_encoding_118.dta")
    Condition
      Warning in `read_dta()`:
      151 text values of 'stata/stata1_encoding_118.dta' have bytes that aren't valid UTF-8.
      i Each invalid sequence was read as the replacement character U+FFFD.
      i In column `kreis1849` (151 values).
      i If the file isn't in UTF-8, set `encoding` to the encoding it's in.

# the invalid text warning lists only the first five columns

    Code
      df <- read_sav("latin1.sav")
    Condition
      Warning in `read_sav()`:
      14 text values of 'latin1.sav' have bytes that aren't valid UTF-8.
      i Each invalid sequence was read as the replacement character U+FFFD.
      i In columns `v1` (2 values), `v2` (2 values), `v3` (2 values), `v4` (2 values), `v5` (2 values), and 2 more.

