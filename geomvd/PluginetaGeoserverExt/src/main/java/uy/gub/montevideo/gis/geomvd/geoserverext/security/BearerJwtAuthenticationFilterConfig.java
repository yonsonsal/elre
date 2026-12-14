package uy.gub.montevideo.gis.geomvd.geoserverext.security;

import org.geoserver.security.config.PreAuthenticatedUserNameFilterConfig;
import org.geoserver.security.config.SecurityAuthFilterConfig;

/**
 * Config del filtro "oidc-bearer" (ver docs/plan-oidc-bearer-geoserver.md). Hereda roleSource /
 * roleServiceName de PreAuthenticatedUserNameFilterConfig - los roles SIEMPRE se resuelven contra
 * el Role Service configurado (jdbc_role_service), nunca desde el token.
 */
public class BearerJwtAuthenticationFilterConfig extends PreAuthenticatedUserNameFilterConfig
        implements SecurityAuthFilterConfig {

    private static final long serialVersionUID = 1L;

    private String jwksUri;
    private String usernameClaim;
    private String expectedIssuer;

    public String getJwksUri() {
        return jwksUri;
    }

    public void setJwksUri(String jwksUri) {
        this.jwksUri = jwksUri;
    }

    public String getUsernameClaim() {
        return usernameClaim;
    }

    public void setUsernameClaim(String usernameClaim) {
        this.usernameClaim = usernameClaim;
    }

    public String getExpectedIssuer() {
        return expectedIssuer;
    }

    public void setExpectedIssuer(String expectedIssuer) {
        this.expectedIssuer = expectedIssuer;
    }
}
