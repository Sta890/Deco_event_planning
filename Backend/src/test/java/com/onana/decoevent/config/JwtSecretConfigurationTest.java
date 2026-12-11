package com.onana.decoevent.config;

import org.junit.jupiter.api.Test;
import org.yaml.snakeyaml.Yaml;

import java.io.InputStream;
import java.util.Map;

import static org.assertj.core.api.Assertions.assertThat;

/**
 * Verrouille la configuration de sécurité : le secret JWT ne doit pas avoir
 * de valeur de repli dans la configuration de base ni dans le profil prod.
 * Les profils local et test fournissent explicitement leur propre valeur.
 */
class JwtSecretConfigurationTest {

    @Test
    void applicationYmlHasNoJwtSecretFallback() throws Exception {
        assertThat(jwtSecretOf("/application.yml")).isEqualTo("${JWT_SECRET}");
    }

    @Test
    void prodProfileRequiresJwtSecret() throws Exception {
        assertThat(jwtSecretOf("/application-prod.yml")).isEqualTo("${JWT_SECRET}");
    }

    @SuppressWarnings("unchecked")
    private String jwtSecretOf(String resource) throws Exception {
        try (InputStream input = getClass().getResourceAsStream(resource)) {
            assertThat(input).as("Ressource %s", resource).isNotNull();

            Map<String, Object> root = new Yaml().load(input);
            Map<String, Object> app = (Map<String, Object>) root.get("app");
            Map<String, Object> jwt = (Map<String, Object>) app.get("jwt");

            return (String) jwt.get("secret");
        }
    }
}
