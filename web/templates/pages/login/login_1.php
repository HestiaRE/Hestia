<div class="login">
	<a href="/" class="u-block u-mb40">
		<img src="<?= tohtml(brand_logo("logo")) ?>" alt="<?= tohtml($_SESSION["APP_NAME"]) ?>" width="108" height="120">
	</a>
	<form id="login-form" method="post" action="/login/">
		<input type="hidden" name="token" value="<?= tohtml($_SESSION["token"]) ?>">
		<h1 class="login-title">
			<?= tohtml(_("Welcome")) ?> <?= tohtml($_SESSION["login"]["username"]) ?>!
		</h1>
		<?php if (!empty($notice)) { ?>
			<div class="inline-alert inline-alert-success u-mb20" role="alert"><i class="fas fa-circle-check"></i><p><?= tohtml($notice) ?></p></div>
		<?php } ?>
		<div class="u-mb20">
			<label for="password" class="form-label u-side-by-side">
				<?= tohtml(_("Password")) ?>
				<?php if ($_SESSION["POLICY_SYSTEM_PASSWORD_RESET"] !== "no") { ?>
					<a class="login-form-link" href="/reset/">
						<?= tohtml(_("Forgot Password")) ?>
					</a>
				<?php } ?>
			</label>
			<div class="u-pos-relative">
				<input type="password" class="form-control password-reveal-input" name="password" id="password" autocomplete="current-password" required autofocus>
				<button type="button" class="password-reveal js-password-reveal" title="<?= tohtml(_("Show password")) ?>" aria-label="<?= tohtml(_("Show password")) ?>" aria-pressed="false">
					<i class="fas fa-eye"></i>
				</button>
			</div>
		</div>
		<div class="u-side-by-side">
			<button type="submit" class="button">
				<i class="fas fa-right-to-bracket"></i><?= tohtml(_("Login")) ?>
			</button>
			<a href="/login/?<?= tohtml(http_build_query(["logout" => 'true'])) ?>" class="button button-secondary">
				<?= tohtml(_("Back")) ?>
			</a>
		</div>
	</form>
</div>
