package uy.gub.montevideo.gis.geomvd.geoserverext.security;

import java.io.IOException;

import javax.servlet.http.HttpServletRequest;

import org.geoserver.security.config.SecurityNamedServiceConfig;
import org.geoserver.security.filter.GeoServerPreAuthenticatedUserNameFilter;
import org.springframework.security.authentication.BadCredentialsException;
import org.springframework.security.oauth2.jwt.Jwt;
import org.springframework.security.oauth2.jwt.JwtDecoder;
import org.springframework.security.oauth2.jwt.JwtException;
import org.springframework.security.oauth2.jwt.JwtValidators;
import org.springframework.security.oauth2.jwt.NimbusJwtDecoder;

/**
 * Autentica pedidos API (QGIS, REST) con "Authorization: Bearer <token>" sin sesion. Sacar y
 * validar el username del JWT es lo UNICO que hace este filtro - resolver sus roles reales contra
 * jdbc_role_service ya lo hace la clase base (GeoServerPreAuthenticatedUserNameFilter), con
 * roleSource=RoleService igual que el login de navegador. Ver docs/plan-oidc-bearer-geoserver.md
 * para el porque (enableResourceServerMode de sec-oidc espera que los roles vengan en el token,
 * lo cual el pliego prohibe - por eso este filtro propio).
 */
public class BearerJwtAuthenticationFilter extends GeoServerPreAuthenticatedUserNameFilter {

    private static final String BEARER_PREFIX = "Bearer ";

    private JwtDecoder jwtDecoder;
    private String usernameClaim;

    @Override
    public void initializeFromConfig(SecurityNamedServiceConfig config) throws IOException {
        super.initializeFromConfig(config);
        BearerJwtAuthenticationFilterConfig cfg = (BearerJwtAuthenticationFilterConfig) config;
        this.usernameClaim = cfg.getUsernameClaim();

        NimbusJwtDecoder decoder = NimbusJwtDecoder.withJwkSetUri(cfg.getJwksUri()).build();
        decoder.setJwtValidator(JwtValidators.createDefaultWithIssuer(cfg.getExpectedIssuer()));
        this.jwtDecoder = decoder;
    }

    @Override
    protected String getPreAuthenticatedPrincipalName(HttpServletRequest request) {
        String header = request.getHeader("Authorization");
        if (header == null || !header.startsWith(BEARER_PREFIX)) {
            // Sin Bearer: no es un error, simplemente este filtro no aplica a este pedido - la
            // clase base no hace nada y la cadena sigue (normalmente cae en "anonymous").
            return null;
        }
        String token = header.substring(BEARER_PREFIX.length());
        try {
            Jwt jwt = jwtDecoder.decode(token);
            return jwt.getClaimAsString(usernameClaim);
        } catch (JwtException e) {
            // Token PRESENTE pero invalido/vencido/alterado: rechazar, no caer a anonimo en
            // silencio (eso ocultaria que el token esta mal, confundiendolo con "no autorizado").
            throw new BadCredentialsException("Token invalido: " + e.getMessage(), e);
        }
    }
}
