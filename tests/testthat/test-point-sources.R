# Model with 5 channels along an east-west line, 10 km apart, in UTM 34N, and
# point sources next to channels 4 and 2 (in this order in the data).
point_source_model <- function() {
  dir <- tempfile("ps-model-")
  dir.create(dir)
  x <- 5e5 + (0:4) * 1e4
  lines <- sf::st_sf(id = 1:5, geometry = sf::st_sfc(lapply(x, function(i)
    sf::st_linestring(rbind(c(i, 5.9e6), c(i, 5.91e6)))), crs = 32634))
  shape <- file.path(dir, "cha.shp")
  # file order differs from the order of chandeg.con
  sf::st_write(lines[c(3, 5, 1, 4, 2), ], shape, quiet = TRUE)
  mid <- sf::st_coordinates(sf::st_transform(suppressWarnings(sf::st_centroid(lines)), 4326))
  writeLines(c("chandeg.con: test",
    "id name gis_id area lat lon elev lcha wst cst ovfl rule out_tot",
    sprintf("%d cha%d 0 10 %.6f %.6f %d %d sta1 0 0 0 0", 1:5, 1:5, mid[, 2], mid[, 1], 101:105, 1:5)),
    file.path(dir, "chandeg.con"))
  writeLines(c("object.cnt: test", "name ls_area tot_area obj hru cha res rec exco lcha",
               "model 1 1 5 0 0 0 0 0 5"), file.path(dir, "object.cnt"))
  writeLines(c("file.cio: test", paste("connect", paste(rep("null", 13), collapse = " ")),
               "exco null null null null null null", "recall null"), file.path(dir, "file.cio"))
  pts <- sf::st_as_sf(data.frame(name = c("two", "four"), Long = x[c(2, 4)] + 300, Lat = 5.909e6),
                      coords = c("Long", "Lat"), crs = 32634, remove = FALSE)
  data <- data.frame(ob_name = rep(c("four", "two"), each = 2), ob_typ = "pt",
                     DATE = as.POSIXct(c("2001-01-01", "2002-01-01"), tz = "UTC"),
                     jday = 1, mo = 1, day_mo = 1, yr = 2001:2002)
  data[c("flo", "sed", "orgn", "sedp", "no3", "solp", "chla", "nh3", "no2", "cbod", "dox",
         "sand", "silt", "clay", "sag", "lag", "gravel", "tmp")] <- 1
  list(dir = dir, shape = shape, pt_lst = list(st = pts, data = tibble::as_tibble(data)))
}

read_connection <- function(dir, file = "exco.con") {
  x <- strsplit(trimws(readLines(file.path(dir, file))[-(1:2)]), "[[:space:]]+")
  data.frame(name = vapply(x, `[`, "", 2), lat = as.numeric(vapply(x, `[`, "", 5)),
             lon = as.numeric(vapply(x, `[`, "", 6)), elev = as.numeric(vapply(x, `[`, "", 7)),
             channel = as.integer(vapply(x, `[`, "", 15)))
}

test_that("point sources go to the nearest channel for every coordinate system", {
  m <- point_source_model()
  wgs <- sf::st_transform(m$pt_lst$st, 4326)
  xy <- sf::st_coordinates(wgs)
  wgs$Long <- xy[, 1]
  wgs$Lat <- xy[, 2]
  for (st in list(m$pt_lst$st, wgs)) {
    for (shape in list(FALSE, m$shape)) {
      pt_lst <- list(st = st, data = m$pt_lst$data)
      capture.output(suppressWarnings(
        prepare_ps(pt_lst, m$dir, constant = TRUE, cha_shape_path = shape)))
      con <- read_connection(m$dir)
      expect_identical(con$name, c("four", "two"))
      expect_identical(con$channel, c(4L, 2L))
      expect_equal(con$elev, c(104, 102))
      expect_equal(con$lon, unname(xy[2:1, 1]), tolerance = 1e-8)
      expect_equal(con$lat, unname(xy[2:1, 2]), tolerance = 1e-8)
    }
  }
})

test_that("yearly point sources use the same channels", {
  m <- point_source_model()
  capture.output(suppressWarnings(prepare_ps(m$pt_lst, m$dir, cha_shape_path = m$shape)))
  expect_identical(read_connection(m$dir, "recall.con")$channel, c(4L, 2L))
})

test_that("inconsistent point source input stops", {
  m <- point_source_model()
  expect_error(capture.output(suppressWarnings(
    prepare_ps(list(st = m$pt_lst$st[1, ], data = m$pt_lst$data), m$dir, constant = TRUE))), "four")
  con <- readLines(file.path(m$dir, "chandeg.con"))
  writeLines(con[-6], file.path(m$dir, "chandeg.con"))
  expect_error(capture.output(
    prepare_ps(m$pt_lst, m$dir, constant = TRUE, cha_shape_path = m$shape)), "not found in 'chandeg.con': 4")
})
