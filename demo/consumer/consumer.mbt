///|
#cfg(target="js")
pub fn open_preview() -> String {
  @render.preview()
}

///|
#cfg(target="native")
pub fn save_image() -> Int {
  @render.save()
}

///|
pub fn enabled() -> Bool {
  @render.shared()
}
