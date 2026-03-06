<?php

defined( 'ABSPATH' ) || exit;

class Arturo_Privacy_Gate {
	public function register() {
		add_action( 'template_redirect', array( $this, 'maybe_gate_private_store' ) );
	}

	public function maybe_gate_private_store() {
		if ( is_admin() || wp_doing_ajax() || current_user_can( 'manage_options' ) ) {
			return;
		}

		if ( ! get_option( Arturo_Site_Provisioner::PRIVATE_STORE_OPTION, 0 ) ) {
			return;
		}

		status_header( 403 );
		nocache_headers();
		echo '<!doctype html><html><head><meta charset="utf-8"><title>Store Coming Soon</title>';
		echo '<style>body{font-family:Montserrat,Arial,sans-serif;background:#1f342f;color:#fffaf3;display:grid;place-items:center;min-height:100vh;margin:0;padding:24px}main{max-width:640px;text-align:center}a{color:#f0b08c}</style>';
		echo '</head><body><main>';
		echo '<h1>Store setup is still in progress.</h1>';
		echo '<p>This Arturo Co storefront is private until the merchant completes onboarding and publishes it.</p>';
		echo '</main></body></html>';
		exit;
	}
}
