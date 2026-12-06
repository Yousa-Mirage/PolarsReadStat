# Builds the package logo, man/figures/logo.png, with hexSticker, and the
# pkgdown favicons made from it.
#
# Usage: Rscript tools/build-logo.R (from the package root)
#
# The artwork is hand-written SVG covering the whole hexagon: viewBox
# 866 x 1000, i.e. hexSticker's hexagon at 500 px per unit, with y pointing
# down. It is rasterised with rsvg and placed under hexSticker's border and
# package name. hexSticker's y runs the other way: y_hex = 2 - y_svg / 500.

library(ggplot2)

sysfonts::font_add_google("Oswald", "Oswald")
showtext::showtext_auto()
showtext::showtext_opts(dpi = 300)

navy <- "#0e2240"

# A flat-shaded polar bear bust looking up to the right. (x, y) is the back
# of the skull; at scale 1 the bust spans x - 175 to x + 178 and y - 125 (nose)
# to y + 430 (bottom of the chest). The head is drawn level, facing right, and
# tilted up by 35 degrees.
polar_bear <- function(x, y, scale) {
  paste0(
    sprintf('<g transform="translate(%g %g) scale(%g)">', x, y, scale),
    # Neck and chest, with shades down the back and the front.
    '<path fill="#f7f9fc" d="',
    "M-175 430 C-165 300 -120 140 -45 40 L0 -10 L100 -5 L74 36 ",
    'Q96 170 158 300 L178 430 Z"/>',
    '<path fill="#d6e2ee" d="',
    'M-175 430 C-165 300 -120 140 -45 40 L-10 170 L-70 430 Z"/>',
    '<path fill="#e2eaf3" d="',
    'M74 36 Q96 170 158 300 L178 430 L112 430 L84 150 Z"/>',
    '<g transform="rotate(-35)">',
    # Head, with a shade under the jaw and a light plane along the muzzle.
    '<path fill="#f7f9fc" d="',
    "M-60 10 L-12 -30 Q-4 -58 18 -58 Q38 -57 40 -40 Q72 -53 112 -45 ",
    "Q152 -37 184 -27 Q201 -22 209 -10 Q214 2 203 8 Q195 14 186 14 ",
    'L152 20 Q163 25 152 33 Q120 47 90 53 Q60 61 40 72 L-20 62 Z"/>',
    '<path fill="#c9d8e8" d="',
    'M152 20 Q163 25 152 33 Q120 47 90 53 Q60 61 40 72 L78 34 Z"/>',
    '<path fill="#ffffff" d="M40 -40 Q72 -53 112 -45 Q152 -37 184 -27 ',
    'L120 -30 Z"/>',
    # Ear, eye, nose and mouth.
    '<ellipse cx="17" cy="-43" rx="9" ry="8" fill="#c3d3e4"/>',
    '<path fill="#0e2240" d="M104 -27 Q116 -33 126 -26 Q114 -21 104 -27 Z"/>',
    '<path fill="#0e2240" d="M190 -24 Q205 -20 210 -8 Q212 0 205 4 ',
    'Q197 -6 186 -12 Z"/>',
    '<path fill="none" stroke="#a9bdd2" stroke-width="3" ',
    'stroke-linecap="round" d="M186 14 L156 19"/>',
    "</g></g>"
  )
}

# A striped lighthouse whose base centre is (x, y), 300 px tall to the dome,
# with beams to both sides.
lighthouse <- function(x, y) {
  tower_h <- 205
  bw <- 40 # half-width at the base
  tw <- 25 # half-width at the top of the tower
  top <- y - tower_h
  half_at <- function(yy) bw + (tw - bw) * (y - yy) / tower_h
  quad <- function(fill, y0, y1) {
    sprintf(
      '<polygon fill="%s" points="%g,%g %g,%g %g,%g %g,%g"/>',
      fill,
      x - half_at(y0),
      y0,
      x + half_at(y0),
      y0,
      x + half_at(y1),
      y1,
      x - half_at(y1),
      y1
    )
  }
  stripes <- vapply(
    0:3,
    function(i) {
      quad(navy, y - (2 * i + 1) * tower_h / 8, y - (2 * i + 2) * tower_h / 8)
    },
    character(1)
  )
  gallery_y <- top - 10
  lamp_top <- gallery_y - 34
  beam_y <- lamp_top + 17
  paste0(
    # Beams fading out from the lamp, drawn behind the tower.
    sprintf(
      paste0(
        '<polygon fill="url(#beam)" transform="translate(%g 0)" ',
        'points="0,%g 420,%g 420,%g"/>',
        '<polygon fill="url(#beam)" transform="translate(%g 0) scale(-1 1)" ',
        'points="0,%g 420,%g 420,%g"/>'
      ),
      x,
      beam_y,
      beam_y - 90,
      beam_y + 90,
      x,
      beam_y,
      beam_y - 90,
      beam_y + 90
    ),
    quad("#ffffff", y, top),
    paste0(stripes, collapse = ""),
    # Gallery, lantern room (with a mullion) and dome.
    sprintf(
      '<rect x="%g" y="%g" width="%g" height="10" fill="%s"/>',
      x - tw - 9,
      gallery_y,
      2 * (tw + 9),
      navy
    ),
    sprintf(
      '<rect x="%g" y="%g" width="%g" height="34" fill="#fff3c4"/>',
      x - tw + 5,
      lamp_top,
      2 * (tw - 5)
    ),
    sprintf(
      '<rect x="%g" y="%g" width="4" height="34" fill="%s"/>',
      x - 2,
      lamp_top,
      navy
    ),
    sprintf(
      '<path fill="%s" d="M%g %g Q%g %g %g %g Z"/>',
      navy,
      x - tw,
      lamp_top,
      x,
      lamp_top - 40,
      x + tw,
      lamp_top
    ),
    sprintf(
      '<circle cx="%g" cy="%g" r="4" fill="%s"/>',
      x,
      lamp_top - 22,
      navy
    )
  )
}

# A flat-shaded iceberg whose waterline is y = 640.
iceberg <- paste0(
  '<polygon fill="#f7f9fc" points="230,640 300,575 380,560 433,575 ',
  '500,555 580,590 640,640"/>',
  '<polygon fill="#d6e3f0" points="433,575 500,555 580,590 640,640 ',
  '470,640"/>',
  '<polygon fill="#e7eef6" points="230,640 300,575 340,640"/>',
  # Underwater part.
  '<polygon fill="#ffffff" fill-opacity="0.22" points="230,640 640,640 ',
  '600,661 520,680 380,678 280,658"/>'
)

water <- paste0(
  '<rect y="640" width="866" height="400" fill="#1a5a9e"/>',
  '<rect x="150" y="652" width="120" height="6" rx="3" fill="#ffffff" ',
  'fill-opacity="0.35"/>',
  '<rect x="610" y="668" width="90" height="6" rx="3" fill="#ffffff" ',
  'fill-opacity="0.35"/>'
)

logo_svg <- paste0(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 866 1000" ',
  'width="1732" height="2000">',
  "<defs>",
  '<clipPath id="hex">',
  '<polygon points="433,0 866,250 866,750 433,1000 0,750 0,250"/>',
  "</clipPath>",
  '<linearGradient id="beam" x1="0" y1="0" x2="1" y2="0">',
  '<stop offset="0" stop-color="#ffffff" stop-opacity="0.4"/>',
  '<stop offset="1" stop-color="#ffffff" stop-opacity="0"/>',
  "</linearGradient>",
  "</defs>",
  '<g clip-path="url(#hex)">',
  '<rect width="866" height="1000" fill="#2a6db5"/>',
  # The scene is enlarged around the waterline (y = 640) and moved so the
  # waterline sits at y = 642, just above the band.
  '<g transform="translate(433 642) scale(1.18) translate(-433 -640)">',
  polar_bear(200, 592, scale = 0.47),
  water,
  lighthouse(433, 575),
  iceberg,
  "</g>",
  # The band behind the package name.
  '<rect y="700" width="866" height="126" fill="#0a2241"/>',
  "</g></svg>"
)

art <- ggplot() +
  annotation_raster(
    as.raster(rsvg::rsvg(charToRaw(logo_svg))),
    xmin = 0,
    xmax = 1,
    ymin = 0,
    ymax = 1,
    interpolate = TRUE
  ) +
  coord_cartesian(xlim = c(0, 1), ylim = c(0, 1), expand = FALSE) +
  theme_void() +
  theme(plot.margin = margin(0, 0, 0, 0))

dir.create("man/figures", showWarnings = FALSE, recursive = TRUE)
hexSticker::sticker(
  art,
  s_x = 1,
  s_y = 1,
  s_width = sqrt(3),
  s_height = 2,
  package = "PolarsReadStat",
  p_x = 1,
  p_y = 0.485,
  p_color = "#ffffff",
  p_family = "Oswald",
  p_fontface = "bold",
  p_size = 4.8,
  h_size = 1.6,
  h_fill = "#2a6db5",
  h_color = "#123f73",
  filename = "man/figures/logo.png",
  dpi = 300
)

# The pkgdown site's favicons, in pkgdown/favicon/, made from the logo.
pkgdown::build_favicons(overwrite = TRUE)
