// Leaflet maps and charts inside the site sheet (modal, tabs) are sized when
// they become visible: a resize lets htmlwidgets recompute them.
$(document).on("shown.bs.modal shown.bs.tab", function () {
  window.dispatchEvent(new Event("resize"));
});
