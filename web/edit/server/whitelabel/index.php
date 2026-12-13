<?php

// The page moved to branding/; kept so a bookmark lands there and an updated box does not serve the old page.
// 308, not 301: a form opened before the update still posts its values.
header("Location: /edit/server/branding/", true, 308);
exit();
