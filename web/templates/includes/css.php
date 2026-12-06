<?php $tab_icon = brand_logo("logo"); ?>
<?php if (str_starts_with($tab_icon, "/images/custom/")): ?>
<link rel="icon" href="<?= tohtml($tab_icon) ?>" type="<?= str_contains($tab_icon, ".png?") ? "image/png" : "image/svg+xml" ?>">
<?php else: ?>
<link rel="alternate icon" href="/images/favicon.png" type="image/png">
<link rel="icon" href="/images/logo.svg" type="image/svg+xml">
<?php endif; ?>
<link rel="stylesheet" href="/css/src/themes/light.css?<?= JS_LATEST_UPDATE ?>">

<?php
$selected_theme = !empty($_SESSION["userTheme"]) ? $_SESSION["userTheme"] : $_SESSION["THEME"];
// light is the base stylesheet; every other theme loads as an overlay on top
if ($selected_theme !== "light") {
	// Load HestiaRE-shipped themes (overwritten with updates) - ($HESTIA/web/css/src/themes/*.css)
	$non_default_theme_path = $_SERVER["HESTIA"] . "/web/css/src/themes/" . $selected_theme . ".css";
	if (file_exists($non_default_theme_path)) {
		echo '<link rel="stylesheet" href="/css/src/themes/' . $selected_theme . ".css?" . JS_LATEST_UPDATE . '">';
	}
	// Load custom theme files ($HESTIA/web/css/src/themes/custom/*.css)
	else {
		$custom_theme_path = $_SERVER["HESTIA"] . "/web/css/src/themes/custom/" . $selected_theme . ".css";
		if (file_exists($custom_theme_path)) {
			echo '<link rel="stylesheet" href="/css/src/themes/custom/' . $selected_theme . ".css?" . JS_LATEST_UPDATE . '">';
		}
	}
}

// The themes carry green; another accent overrides it after the theme, in the dark or the light shades.
$accent = basename($_SESSION["THEME_ACCENT"] ?? "");
if ($accent !== "" && $accent !== "green") {
	$accent_file = $accent . (str_starts_with((string) $selected_theme, "dark") ? "-dark" : "") . ".css";
	if (file_exists($_SERVER["HESTIA"] . "/web/css/src/accents/" . $accent_file)) {
		echo '<link rel="stylesheet" href="/css/src/accents/' . $accent_file . "?" . JS_LATEST_UPDATE . '">';
	}
}

?>
