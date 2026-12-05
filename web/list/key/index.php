<?php

use function Hestiacp\quoteshellarg\quoteshellarg;

$TAB = "USER";

// Main include
include $_SERVER["DOCUMENT_ROOT"] . "/inc/main.php";
deny_root_target();

if ($_SESSION["userContext"] === "admin" && !empty($_GET["user"])) {
	$user = quoteshellarg($_GET["user"]);
}
// ?alias=1: the customer or the admin at the secondary user's keys. A secondary user only ever has its own.
$key_alias = !$is_alias && !empty($_GET["alias"]) ? "1" : null;
$key_target = $is_alias || $key_alias ? " alias" : "";
$key_alias_name = $is_alias ? $_SESSION["alias"] : ($key_alias ? cli_json("h-list-user-alias " . $user . " json")["NAME"] ?? "" : "");

exec(HESTIA_CMD . "h-list-user-ssh-key " . $user . " json" . $key_target, $output, $return_var);
if ($return_var > 0) {
	check_return_code_redirect($return_var, $output, "/");
}
// A user with no key at all makes the command answer with nothing, and the list template would
// iterate a null
$data = json_decode(implode("", $output), true) ?: [];

// Render page\
render_page($user, $TAB, "list_key");

// Back uri
$_SESSION["back"] = $_SERVER["REQUEST_URI"];
