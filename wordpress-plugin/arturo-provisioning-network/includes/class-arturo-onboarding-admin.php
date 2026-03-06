<?php

defined( 'ABSPATH' ) || exit;

class Arturo_Onboarding_Admin {
	public function register() {
		add_action( 'admin_menu', array( $this, 'register_menu' ) );
		add_action( 'admin_post_arturo_onboarding_advance', array( $this, 'handle_advance' ) );
		add_action( 'admin_post_arturo_onboarding_publish', array( $this, 'handle_publish' ) );
		add_action( 'init', array( $this, 'consume_onboarding_token' ) );
	}

	public function register_menu() {
		add_menu_page(
			'Arturo Onboarding',
			'Arturo Onboarding',
			'manage_options',
			'arturo-onboarding',
			array( $this, 'render_page' ),
			'dashicons-store'
		);
	}

	public function render_page() {
		$state = get_option( Arturo_Site_Provisioner::ONBOARDING_STATE_OPTION, array() );
		$steps = isset( $state['steps'] ) ? $state['steps'] : array();
		$current_step = isset( $state['currentStep'] ) ? $state['currentStep'] : '';
		$completed = isset( $state['completedSteps'] ) ? (array) $state['completedSteps'] : array();

		echo '<div class="wrap"><h1>Arturo Co Store Onboarding</h1>';
		echo '<p>Use this checklist to finish setting up the storefront before publishing it.</p>';
		echo '<ol>';

		foreach ( $steps as $step ) {
			$status = in_array( $step['id'], $completed, true ) ? 'Complete' : ( $step['id'] === $current_step ? 'Current' : 'Pending' );
			printf(
				'<li><strong>%1$s</strong> <em>%2$s</em></li>',
				esc_html( $step['label'] ),
				esc_html( $status )
			);
		}

		echo '</ol>';

		echo '<form method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
		wp_nonce_field( 'arturo_onboarding_advance' );
		echo '<input type="hidden" name="action" value="arturo_onboarding_advance" />';
		submit_button( 'Complete Current Step' );
		echo '</form>';

		echo '<form method="post" action="' . esc_url( admin_url( 'admin-post.php' ) ) . '">';
		wp_nonce_field( 'arturo_onboarding_publish' );
		echo '<input type="hidden" name="action" value="arturo_onboarding_publish" />';
		submit_button( 'Publish Store', 'primary' );
		echo '</form>';

		echo '</div>';
	}

	public function handle_advance() {
		check_admin_referer( 'arturo_onboarding_advance' );

		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( 'Unauthorized' );
		}

		$state = get_option( Arturo_Site_Provisioner::ONBOARDING_STATE_OPTION, array() );

		if ( empty( $state['steps'] ) || empty( $state['currentStep'] ) ) {
			wp_safe_redirect( admin_url( 'admin.php?page=arturo-onboarding' ) );
			exit;
		}

		$current_index = $this->get_step_index( $state['steps'], $state['currentStep'] );

		if ( ! in_array( $state['currentStep'], $state['completedSteps'], true ) ) {
			$state['completedSteps'][] = $state['currentStep'];
		}

		if ( isset( $state['steps'][ $current_index + 1 ] ) ) {
			$state['currentStep'] = $state['steps'][ $current_index + 1 ]['id'];
		}

		update_option( Arturo_Site_Provisioner::ONBOARDING_STATE_OPTION, $state );
		update_option( Arturo_Site_Provisioner::PRIVATE_STORE_OPTION, 1 );
		wp_safe_redirect( admin_url( 'admin.php?page=arturo-onboarding' ) );
		exit;
	}

	public function handle_publish() {
		check_admin_referer( 'arturo_onboarding_publish' );

		if ( ! current_user_can( 'manage_options' ) ) {
			wp_die( 'Unauthorized' );
		}

		$state = get_option( Arturo_Site_Provisioner::ONBOARDING_STATE_OPTION, array() );

		if ( ! empty( $state['completedSteps'] ) && ! in_array( 'publish', $state['completedSteps'], true ) ) {
			$state['completedSteps'][] = 'publish';
		}

		$state['currentStep'] = 'publish';

		update_option( Arturo_Site_Provisioner::ONBOARDING_STATE_OPTION, $state );
		update_option( Arturo_Site_Provisioner::PRIVATE_STORE_OPTION, 0 );

		wp_safe_redirect( admin_url( 'admin.php?page=arturo-onboarding&published=1' ) );
		exit;
	}

	public function consume_onboarding_token() {
		if ( empty( $_GET['arturo_onboarding_token'] ) ) {
			return;
		}

		$token = sanitize_text_field( wp_unslash( $_GET['arturo_onboarding_token'] ) );
		$data  = get_transient( Arturo_Site_Provisioner::ONBOARDING_TOKEN_PREFIX . $token );

		if ( empty( $data['user_id'] ) ) {
			return;
		}

		$user_id = (int) $data['user_id'];

		wp_set_current_user( $user_id );
		wp_set_auth_cookie( $user_id, true );
		delete_transient( Arturo_Site_Provisioner::ONBOARDING_TOKEN_PREFIX . $token );

		wp_safe_redirect( admin_url( 'admin.php?page=arturo-onboarding' ) );
		exit;
	}

	private function get_step_index( $steps, $current_step ) {
		foreach ( $steps as $index => $step ) {
			if ( isset( $step['id'] ) && $step['id'] === $current_step ) {
				return (int) $index;
			}
		}

		return 0;
	}
}
