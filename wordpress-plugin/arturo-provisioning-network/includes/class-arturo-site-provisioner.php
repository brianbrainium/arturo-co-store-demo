<?php

defined( 'ABSPATH' ) || exit;

class Arturo_Site_Provisioner {
	const STORE_ID_OPTION          = 'arturo_store_id';
	const PRIVATE_STORE_OPTION     = 'arturo_private_store';
	const OWNER_EMAIL_OPTION       = 'arturo_store_owner_email';
	const ONBOARDING_STATE_OPTION  = 'arturo_onboarding_state';
	const ONBOARDING_TOKEN_PREFIX  = 'arturo_onboarding_token_';
	const TEMPLATE_THEME_OPTION    = 'arturo_storefront_theme';
	const SHARED_SECRET_OPTION     = 'arturo_provisioning_shared_secret';

	public function provision_draft_store( $payload ) {
		if ( ! is_multisite() ) {
			return new WP_Error( 'arturo_not_multisite', 'WordPress multisite is required for Arturo provisioning.', array( 'status' => 500 ) );
		}

		$store_id         = sanitize_text_field( $payload['storeId'] );
		$store_name       = sanitize_text_field( $payload['storeName'] );
		$site_slug        = sanitize_title( $payload['siteSlug'] );
		$owner_email      = sanitize_email( $payload['ownerEmail'] );
		$onboarding_token = sanitize_text_field( $payload['onboardingToken'] );

		if ( empty( $store_id ) || empty( $store_name ) || empty( $site_slug ) || empty( $owner_email ) || empty( $onboarding_token ) ) {
			return new WP_Error( 'arturo_invalid_payload', 'Provisioning payload is missing required fields.', array( 'status' => 400 ) );
		}

		$user = $this->get_or_create_user( $owner_email, $store_name );
		if ( is_wp_error( $user ) ) {
			return $user;
		}

		$site_details = $this->resolve_site_details( $site_slug );
		$site         = $this->find_existing_site( $site_details['domain'], $site_details['path'] );

		if ( $site ) {
			$blog_id = (int) $site->blog_id;
		} else {
			$blog_id = wpmu_create_blog(
				$site_details['domain'],
				$site_details['path'],
				$store_name,
				$user->ID,
				array(
					'public' => 0,
				),
				get_current_network_id()
			);
		}

		if ( is_wp_error( $blog_id ) ) {
			return $blog_id;
		}

		add_user_to_blog( $blog_id, $user->ID, 'administrator' );

		switch_to_blog( $blog_id );
		$this->configure_site( $store_id, $store_name, $owner_email, $onboarding_token, $user->ID );
		restore_current_blog();

		$site_url = get_home_url( $blog_id, '/' );

		return array(
			'siteUrl'       => trailingslashit( $site_url ),
			'onboardingUrl' => add_query_arg( 'arturo_onboarding_token', rawurlencode( $onboarding_token ), trailingslashit( $site_url ) ),
			'wpSiteId'      => $blog_id,
			'wpUserId'      => $user->ID,
		);
	}

	public function get_shared_secret() {
		$secret = getenv( 'ARTURO_PROVISIONING_SHARED_SECRET' );

		if ( $secret ) {
			return $secret;
		}

		$network_id = get_current_network_id();
		$secret     = get_network_option( $network_id, self::SHARED_SECRET_OPTION, '' );

		return is_string( $secret ) ? $secret : '';
	}

	private function get_or_create_user( $email, $store_name ) {
		$user = get_user_by( 'email', $email );

		if ( $user ) {
			return $user;
		}

		$username = sanitize_user( current( explode( '@', $email ) ), true );

		if ( empty( $username ) ) {
			$username = 'arturo-owner';
		}

		$base_username = $username;
		$counter       = 2;

		while ( username_exists( $username ) ) {
			$username = $base_username . $counter;
			$counter++;
		}

		$user_id = wp_create_user( $username, wp_generate_password( 24, true, true ), $email );

		if ( is_wp_error( $user_id ) ) {
			return $user_id;
		}

		wp_update_user(
			array(
				'ID'           => $user_id,
				'display_name' => $store_name . ' Owner',
			)
		);

		return get_user_by( 'id', $user_id );
	}

	private function resolve_site_details( $slug ) {
		$network = get_network();
		$domain  = $network->domain;
		$path    = $network->path;

		if ( is_subdomain_install() ) {
			return array(
				'domain' => $slug . '.' . preg_replace( '/^www\./', '', $domain ),
				'path'   => '/',
			);
		}

		return array(
			'domain' => $domain,
			'path'   => trailingslashit( $path . $slug ),
		);
	}

	private function find_existing_site( $domain, $path ) {
		$sites = get_sites(
			array(
				'domain' => $domain,
				'path'   => $path,
				'number' => 1,
			)
		);

		if ( empty( $sites ) ) {
			return null;
		}

		return $sites[0];
	}

	private function configure_site( $store_id, $store_name, $owner_email, $onboarding_token, $user_id ) {
		require_once ABSPATH . 'wp-admin/includes/plugin.php';

		update_option( 'blogname', $store_name );
		update_option( self::STORE_ID_OPTION, $store_id );
		update_option( self::OWNER_EMAIL_OPTION, $owner_email );
		update_option( self::PRIVATE_STORE_OPTION, 1 );
		update_option( 'blog_public', 0 );
		update_option(
			self::ONBOARDING_STATE_OPTION,
			array(
				'currentStep'    => 'confirm-brand',
				'completedSteps' => array(),
				'steps'          => $this->get_onboarding_steps(),
			)
		);

		set_transient(
			self::ONBOARDING_TOKEN_PREFIX . $onboarding_token,
			array(
				'user_id' => (int) $user_id,
			),
			4 * HOUR_IN_SECONDS
		);

		$this->activate_theme();
		$this->activate_woocommerce_if_available();
		$this->ensure_default_pages();
		$this->seed_catalog();
	}

	private function activate_theme() {
		$theme = get_network_option( get_current_network_id(), self::TEMPLATE_THEME_OPTION, get_option( 'stylesheet' ) );

		if ( $theme && wp_get_theme( $theme )->exists() ) {
			switch_theme( $theme );
		}
	}

	private function activate_woocommerce_if_available() {
		$plugin = 'woocommerce/woocommerce.php';

		if ( file_exists( WP_PLUGIN_DIR . '/woocommerce/woocommerce.php' ) && ! is_plugin_active( $plugin ) ) {
			activate_plugin( $plugin, '', false, true );
		}
	}

	private function ensure_default_pages() {
		$pages = array(
			'shop'     => 'Shop',
			'cart'     => 'Cart',
			'checkout' => 'Checkout',
			'account'  => 'My Account',
		);

		foreach ( $pages as $key => $title ) {
			$page = get_page_by_title( $title );

			if ( $page ) {
				$page_id = (int) $page->ID;
			} else {
				$page_id = wp_insert_post(
					array(
						'post_title'  => $title,
						'post_status' => 'publish',
						'post_type'   => 'page',
					)
				);
			}

			if ( 'shop' === $key ) {
				update_option( 'woocommerce_shop_page_id', $page_id );
			} elseif ( 'cart' === $key ) {
				update_option( 'woocommerce_cart_page_id', $page_id );
			} elseif ( 'checkout' === $key ) {
				update_option( 'woocommerce_checkout_page_id', $page_id );
			} elseif ( 'account' === $key ) {
				update_option( 'woocommerce_myaccount_page_id', $page_id );
			}
		}

		update_option( 'woocommerce_store_address', 'Provisioned by Arturo Co' );
		update_option( 'woocommerce_store_city', 'Draft Store' );
		update_option( 'woocommerce_default_country', 'US:TX' );
	}

	private function seed_catalog() {
		$catalog_path = dirname( dirname( __FILE__ ) ) . '/seed-catalog.json';

		if ( ! file_exists( $catalog_path ) ) {
			return;
		}

		$catalog = json_decode( file_get_contents( $catalog_path ), true );

		if ( empty( $catalog['products'] ) || ! is_array( $catalog['products'] ) ) {
			return;
		}

		foreach ( $catalog['products'] as $product ) {
			if ( empty( $product['name'] ) ) {
				continue;
			}

			$existing = get_page_by_title( $product['name'], OBJECT, 'product' );
			if ( $existing ) {
				continue;
			}

			$product_id = wp_insert_post(
				array(
					'post_title'   => sanitize_text_field( $product['name'] ),
					'post_content' => isset( $product['description'] ) ? wp_kses_post( $product['description'] ) : '',
					'post_status'  => 'publish',
					'post_type'    => 'product',
				)
			);

			if ( is_wp_error( $product_id ) ) {
				continue;
			}

			update_post_meta( $product_id, '_regular_price', isset( $product['price'] ) ? (string) $product['price'] : '0' );
			update_post_meta( $product_id, '_price', isset( $product['price'] ) ? (string) $product['price'] : '0' );

			if ( ! empty( $product['category'] ) ) {
				wp_set_object_terms( $product_id, sanitize_text_field( $product['category'] ), 'product_cat', false );
			}
		}
	}

	private function get_onboarding_steps() {
		return array(
			array(
				'id'    => 'confirm-brand',
				'label' => 'Confirm brand',
			),
			array(
				'id'    => 'customize-theme',
				'label' => 'Choose colors and logo',
			),
			array(
				'id'    => 'select-catalog',
				'label' => 'Select catalog',
			),
			array(
				'id'    => 'set-support',
				'label' => 'Set support details',
			),
			array(
				'id'    => 'review-store',
				'label' => 'Review store',
			),
			array(
				'id'    => 'publish',
				'label' => 'Publish store',
			),
		);
	}
}
