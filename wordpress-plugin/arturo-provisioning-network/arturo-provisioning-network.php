<?php
/**
 * Plugin Name: Arturo Provisioning Network
 * Description: Network provisioning tools for Arturo Co real-time WooCommerce storefront creation.
 * Version: 0.1.0
 * Author: Arturo Co
 * Network: true
 */

defined( 'ABSPATH' ) || exit;

require_once __DIR__ . '/includes/class-arturo-site-provisioner.php';
require_once __DIR__ . '/includes/class-arturo-provisioning-rest-controller.php';
require_once __DIR__ . '/includes/class-arturo-onboarding-admin.php';
require_once __DIR__ . '/includes/class-arturo-privacy-gate.php';

function arturo_provisioning_network_bootstrap() {
	$provisioner = new Arturo_Site_Provisioner();

	$rest_controller = new Arturo_Provisioning_REST_Controller( $provisioner );
	$rest_controller->register();

	$onboarding_admin = new Arturo_Onboarding_Admin();
	$onboarding_admin->register();

	$privacy_gate = new Arturo_Privacy_Gate();
	$privacy_gate->register();
}

add_action( 'plugins_loaded', 'arturo_provisioning_network_bootstrap' );
