<?php

defined( 'ABSPATH' ) || exit;

class Arturo_Provisioning_REST_Controller {
	/**
	 * @var Arturo_Site_Provisioner
	 */
	private $provisioner;

	public function __construct( Arturo_Site_Provisioner $provisioner ) {
		$this->provisioner = $provisioner;
	}

	public function register() {
		add_action( 'rest_api_init', array( $this, 'register_routes' ) );
	}

	public function register_routes() {
		register_rest_route(
			'arturo-provisioning/v1',
			'/provision-draft-store',
			array(
				'methods'             => WP_REST_Server::CREATABLE,
				'callback'            => array( $this, 'handle_provision_store' ),
				'permission_callback' => array( $this, 'check_secret' ),
			)
		);
	}

	public function check_secret( WP_REST_Request $request ) {
		$provided = (string) $request->get_header( 'X-Arturo-Secret' );
		$expected = $this->provisioner->get_shared_secret();

		if ( empty( $expected ) ) {
			return new WP_Error( 'arturo_missing_secret', 'The Arturo provisioning shared secret is not configured.', array( 'status' => 500 ) );
		}

		if ( ! hash_equals( $expected, $provided ) ) {
			return new WP_Error( 'arturo_invalid_secret', 'Invalid provisioning secret.', array( 'status' => 403 ) );
		}

		return true;
	}

	public function handle_provision_store( WP_REST_Request $request ) {
		$payload = $request->get_json_params();
		$result  = $this->provisioner->provision_draft_store( $payload );

		if ( is_wp_error( $result ) ) {
			return $result;
		}

		return rest_ensure_response( $result );
	}
}
