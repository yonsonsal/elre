package uy.gub.montevideo.gis.geomvd.geoserverext.web;

import java.io.IOException;
import java.io.Serializable;
import java.util.ArrayList;
import java.util.Collection;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Map;
import java.util.Set;
import java.util.TreeMap;
import java.util.TreeSet;

import org.apache.wicket.Component;
import org.apache.wicket.ajax.AjaxRequestTarget;
import org.apache.wicket.markup.html.WebMarkupContainer;
import org.apache.wicket.markup.html.basic.Label;
import org.apache.wicket.markup.html.form.Form;
import org.apache.wicket.markup.html.form.SubmitLink;
import org.apache.wicket.markup.html.form.TextField;
import org.apache.wicket.markup.html.link.Link;
import org.apache.wicket.markup.html.list.ListItem;
import org.apache.wicket.model.IModel;
import org.apache.wicket.model.LoadableDetachableModel;
import org.apache.wicket.model.Model;
import org.apache.wicket.model.PropertyModel;

import org.geoserver.security.GeoServerRoleService;
import org.geoserver.security.GeoServerRoleStore;
import org.geoserver.security.impl.GeoServerRole;
import org.geoserver.security.web.AbstractSecurityPage;
import org.geoserver.security.web.role.RolePaletteFormComponent;
import org.geoserver.web.wicket.GeoServerDataProvider;
import org.geoserver.web.wicket.GeoServerTablePanel;
import org.geoserver.web.wicket.SimpleAjaxLink;

/**
 * Pantalla de administracion de roles/usuarios para la variante "Windows nativo + AD FS" (Fase C
 * / gap de pliego): permite al Administrador del Sistema crear roles (por workspace o sueltos) y
 * dar de alta/asignar/renombrar/quitar usuarios sin acceso tecnico a la base de datos.
 *
 * Cliente delgado de GeoServerRoleStore contra el Role Service "jdbc_role_service" - no usa JDBC
 * propio. Confirmado empiricamente (2026-12-12) que esta API permite asociar un rol a un username
 * que nunca existio en ningun User/Group Service, asi que no hace falta ningun paso previo de
 * "alta de usuario" por separado: dar de alta ES asignarle su primer rol.
 *
 * GeoServerSecuredPage (heredada via AbstractSecurityPage) ya exige ROLE_ADMINISTRATOR para ver
 * esta pagina - coincide con "el Administrador del Sistema" del pliego, sin codigo extra.
 *
 * Las 3 tablas (catalogo de roles, asignacion de roles, usuarios con roles) usan
 * GeoServerTablePanel/GeoServerDataProvider/SimpleAjaxLink - el mismo framework que las paginas
 * nativas de Seguridad > Usuarios/Grupos/Roles de GeoServer - para heredar gratis el look nativo
 * (buscador, orden por columna, paginado) en vez de CSS/paginado a medida.
 */
public class UserRoleManagementPage extends AbstractSecurityPage {

    private static final String ROLE_SERVICE_NAME = "jdbc_role_service";

    private String wsName = "";
    private String newRoleName = "";

    private String searchQuery = "";
    private List<String> searchMatches = new ArrayList<>();

    private String selectedUsername = null;
    private boolean isNewSelection = false;
    private List<GeoServerRole> pendingRoleObjects = new ArrayList<>();
    private String renameValue = "";

    private boolean saveError = false;
    private boolean savedFlash = false;

    private WebMarkupContainer searchBox;
    private WebMarkupContainer selectedContainer;
    private GeoServerTablePanel<String> rolesCatalogTable;
    private RolePaletteFormComponent assignRolesPalette;
    private GeoServerTablePanel<UserRow> usersTable;

    public static class UserRow implements Serializable {
        String username;
        String rolesLabel;

        UserRow(String username, String rolesLabel) {
            this.username = username;
            this.rolesLabel = rolesLabel;
        }

        public String getUsername() { return username; }
        public String getRolesLabel() { return rolesLabel; }
    }

    public UserRoleManagementPage() {
        Form<Void> form = new Form<>("mainForm");
        add(form);

        // --- Crear roles ---
        form.add(new TextField<>("wsName", new PropertyModel<>(this, "wsName")));
        form.add(new SubmitLink("createWsRolesLink") {
            @Override
            public void onSubmit() {
                String name = safeTrim(wsName);
                if (name.isEmpty()) return;
                try {
                    GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
                    for (String suffix : new String[] { ".r", ".w", ".a" }) {
                        String roleName = name + suffix;
                        if (store.getRoleByName(roleName) == null) {
                            store.addRole(store.createRoleObject(roleName));
                        }
                    }
                    store.store();
                    wsName = "";
                } catch (IOException e) {
                    error("No se pudieron crear los roles del workspace: " + e.getMessage());
                }
            }
        });

        form.add(new TextField<>("newRoleName", new PropertyModel<>(this, "newRoleName")));
        form.add(new SubmitLink("createSingleRoleLink") {
            @Override
            public void onSubmit() {
                String name = safeTrim(newRoleName);
                if (name.isEmpty()) return;
                try {
                    GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
                    if (store.getRoleByName(name) == null) {
                        store.addRole(store.createRoleObject(name));
                        store.store();
                    }
                    newRoleName = "";
                } catch (IOException e) {
                    error("No se pudo crear el rol: " + e.getMessage());
                }
            }
        });

        rolesCatalogTable = new GeoServerTablePanel<String>("rolesCatalogTable",
                new RoleCatalogProvider(), false) {
            @Override
            protected Component getComponentForProperty(String id, IModel<String> itemModel,
                    GeoServerDataProvider.Property<String> property) {
                String roleName = itemModel.getObject();
                if ("Acciones".equals(property.getName())) {
                    return new SimpleAjaxLink<String>(id, itemModel, Model.of("Quitar")) {
                        @Override
                        protected void onClick(AjaxRequestTarget target) {
                            removeRole(roleName);
                            target.add(rolesCatalogTable, selectedContainer, usersTable);
                        }
                    };
                }
                return new Label(id, roleName);
            }

            @Override
            protected IModel<String> getPropertyTitle(GeoServerDataProvider.Property<String> property) {
                return Model.of(property.getName());
            }
        };
        rolesCatalogTable.setOutputMarkupId(true);
        form.add(rolesCatalogTable);

        // --- Buscar o dar de alta un usuario ---
        searchBox = new WebMarkupContainer("searchBox") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                setVisible(selectedUsername == null);
            }
        };
        searchBox.setOutputMarkupPlaceholderTag(true);
        form.add(searchBox);

        searchBox.add(new TextField<>("searchQuery", new PropertyModel<>(this, "searchQuery")));
        searchBox.add(new SubmitLink("searchLink") {
            @Override
            public void onSubmit() {
                String q = safeTrim(searchQuery).toLowerCase();
                searchMatches = q.isEmpty() ? new ArrayList<>() : allUsernames().stream()
                        .filter(u -> u.toLowerCase().contains(q))
                        .limit(5)
                        .collect(java.util.stream.Collectors.toList());
            }
        });

        org.apache.wicket.markup.html.list.ListView<String> suggestionsView =
                new org.apache.wicket.markup.html.list.ListView<>("searchResultsView",
                        new PropertyModel<>(this, "searchMatches")) {
            @Override
            protected void populateItem(ListItem<String> item) {
                String candidate = item.getModelObject();
                Link<Void> pickUserLink = new Link<Void>("pickUserLink") {
                    @Override
                    public void onClick() {
                        selectExistingUser(candidate);
                    }
                };
                // candidateName esta anidado dentro del <a wicket:id="pickUserLink"> en el markup,
                // mismo caso que newUsernamePreview/createNewLink mas abajo: tiene que ser hijo del
                // link, no sibling agregado directo al ListItem.
                pickUserLink.add(new Label("candidateName", candidate));
                item.add(pickUserLink);
            }
        };
        searchBox.add(suggestionsView);

        WebMarkupContainer createNewContainer = new WebMarkupContainer("createNewContainer") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                String q = safeTrim(searchQuery);
                setVisible(!q.isEmpty() && !allUsernames().contains(q) && searchMatches.isEmpty());
            }
        };
        createNewContainer.setOutputMarkupPlaceholderTag(true);
        searchBox.add(createNewContainer);
        SubmitLink createNewLink = new SubmitLink("createNewLink") {
            @Override
            public void onSubmit() {
                String name = safeTrim(searchQuery);
                if (name.isEmpty()) return;
                selectedUsername = name;
                isNewSelection = true;
                pendingRoleObjects = new ArrayList<>();
                searchQuery = "";
                searchMatches = new ArrayList<>();
                saveError = false;
                savedFlash = false;
            }
        };
        // newUsernamePreview está anidado dentro del <a wicket:id="createNewLink"> en el markup,
        // asi que tiene que agregarse como hijo de ese componente, no como sibling en el container
        // (si no, Wicket tira "Unable to find component ... Found with similar names").
        createNewLink.add(new Label("newUsernamePreview", new PropertyModel<>(this, "searchQuery")));
        createNewContainer.add(createNewLink);

        // --- Panel del usuario seleccionado ---
        selectedContainer = new WebMarkupContainer("selectedContainer") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                setVisible(selectedUsername != null);
            }
        };
        selectedContainer.setOutputMarkupPlaceholderTag(true);
        form.add(selectedContainer);

        selectedContainer.add(new Label("selectedUsernameLabel", new PropertyModel<>(this, "selectedUsername")));
        selectedContainer.add(new Label("newBadge", "nuevo, sin guardar") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                setVisible(isNewSelection);
            }
        });
        selectedContainer.add(new Link<Void>("clearSelectionLink") {
            @Override
            public void onClick() {
                selectedUsername = null;
                isNewSelection = false;
                pendingRoleObjects = new ArrayList<>();
                renameValue = "";
                saveError = false;
                savedFlash = false;
            }
        });

        WebMarkupContainer renameContainer = new WebMarkupContainer("renameContainer") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                setVisible(selectedUsername != null && !isNewSelection);
            }
        };
        renameContainer.setOutputMarkupPlaceholderTag(true);
        selectedContainer.add(renameContainer);
        renameContainer.add(new TextField<>("renameValue", new PropertyModel<>(this, "renameValue")));
        renameContainer.add(new SubmitLink("renameLink") {
            @Override
            public void onSubmit() {
                String newName = safeTrim(renameValue);
                if (newName.isEmpty() || newName.equals(selectedUsername)) return;
                try {
                    GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
                    for (GeoServerRole role : new TreeSet<>(store.getRolesForUser(selectedUsername))) {
                        store.disAssociateRoleFromUser(role, selectedUsername);
                        store.associateRoleToUser(role, newName);
                    }
                    store.store();
                    selectedUsername = newName;
                    renameValue = "";
                } catch (IOException e) {
                    error("No se pudo renombrar el usuario: " + e.getMessage());
                }
            }
        });
        renameContainer.add(new Link<Void>("removeUserLink") {
            @Override
            public void onClick() {
                try {
                    GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
                    for (GeoServerRole role : new TreeSet<>(store.getRolesForUser(selectedUsername))) {
                        store.disAssociateRoleFromUser(role, selectedUsername);
                    }
                    store.store();
                } catch (IOException e) {
                    error("No se pudo quitar el usuario: " + e.getMessage());
                }
                selectedUsername = null;
                isNewSelection = false;
                pendingRoleObjects = new ArrayList<>();
            }
        });

        // RolePaletteFormComponent: el mismo widget nativo que usan EditUserPage/NewUserPage de
        // GeoServer para asignar varios roles a un usuario (lista dual con buscador) - evita el
        // intento anterior de meter un CheckBox dentro de una celda de GeoServerTablePanel, que
        // Wicket rechaza (CheckBox exige un tag <input>, GeoServerTablePanel.html da un <span>).
        assignRolesPalette = new RolePaletteFormComponent("assignRolesPalette",
                new PropertyModel<>(this, "pendingRoleObjects"),
                new LoadableDetachableModel<List<GeoServerRole>>() {
                    @Override
                    protected List<GeoServerRole> load() {
                        return allRoleObjects();
                    }
                });
        selectedContainer.add(assignRolesPalette);

        selectedContainer.add(new SubmitLink("saveLink") {
            @Override
            public void onSubmit() {
                List<GeoServerRole> selected = assignRolesPalette.getSelectedRoles();
                if (isNewSelection && selected.isEmpty()) {
                    saveError = true;
                    savedFlash = false;
                    return;
                }
                try {
                    GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
                    Collection<GeoServerRole> original = new TreeSet<>(store.getRolesForUser(selectedUsername));
                    Collection<GeoServerRole> toAdd = new ArrayList<>();
                    Collection<GeoServerRole> toRemove = new ArrayList<>();
                    assignRolesPalette.diff(original, toAdd, toRemove);
                    for (GeoServerRole role : toRemove) {
                        store.disAssociateRoleFromUser(role, selectedUsername);
                    }
                    for (GeoServerRole role : toAdd) {
                        store.associateRoleToUser(role, selectedUsername);
                    }
                    store.store();
                    saveError = false;
                    savedFlash = true;
                    isNewSelection = false;
                    if (selected.isEmpty()) {
                        selectedUsername = null;
                    }
                } catch (IOException e) {
                    error("No se pudieron guardar los cambios: " + e.getMessage());
                }
            }
        });
        selectedContainer.add(new Label("saveErrorLabel", "Elegí al menos un rol para dar de alta este usuario.") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                setVisible(saveError);
            }
        });
        selectedContainer.add(new Label("savedFlashLabel", "Guardado ✓") {
            @Override
            protected void onConfigure() {
                super.onConfigure();
                setVisible(savedFlash);
            }
        });

        // --- Usuarios con roles asignados ---
        usersTable = new GeoServerTablePanel<UserRow>("usersTable", new UsersProvider(), false) {
            @Override
            protected Component getComponentForProperty(String id, IModel<UserRow> itemModel,
                    GeoServerDataProvider.Property<UserRow> property) {
                UserRow row = itemModel.getObject();
                switch (property.getName()) {
                    case "Editar":
                        return new SimpleAjaxLink<UserRow>(id, itemModel, Model.of("Editar")) {
                            @Override
                            protected void onClick(AjaxRequestTarget target) {
                                selectExistingUser(row.getUsername());
                                target.add(searchBox, selectedContainer);
                            }
                        };
                    case "Quitar":
                        return new SimpleAjaxLink<UserRow>(id, itemModel, Model.of("Quitar")) {
                            @Override
                            protected void onClick(AjaxRequestTarget target) {
                                try {
                                    GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
                                    for (GeoServerRole role :
                                            new TreeSet<>(store.getRolesForUser(row.getUsername()))) {
                                        store.disAssociateRoleFromUser(role, row.getUsername());
                                    }
                                    store.store();
                                } catch (IOException e) {
                                    error("No se pudo quitar el usuario: " + e.getMessage());
                                }
                                if (row.getUsername().equals(selectedUsername)) {
                                    selectedUsername = null;
                                }
                                target.add(usersTable, selectedContainer);
                            }
                        };
                    case "Roles":
                        return new Label(id, row.getRolesLabel());
                    default:
                        return new Label(id, row.getUsername());
                }
            }

            @Override
            protected IModel<String> getPropertyTitle(GeoServerDataProvider.Property<UserRow> property) {
                return Model.of(property.getName());
            }
        };
        usersTable.setOutputMarkupId(true);
        form.add(usersTable);
    }

    private class RoleCatalogProvider extends GeoServerDataProvider<String> {
        @Override
        protected List<String> getItems() {
            return new ArrayList<>(allRoleNames());
        }

        @Override
        protected List<Property<String>> getProperties() {
            List<Property<String>> props = new ArrayList<>();
            props.add(new AbstractProperty<String>("Rol") {
                @Override
                public Object getPropertyValue(String item) { return item; }
            });
            props.add(new AbstractProperty<String>("Acciones") {
                @Override
                public Object getPropertyValue(String item) { return item; }

                @Override
                public boolean isSearchable() { return false; }
            });
            return props;
        }
    }

    private class UsersProvider extends GeoServerDataProvider<UserRow> {
        @Override
        protected List<UserRow> getItems() {
            return loadUserRows();
        }

        @Override
        protected List<Property<UserRow>> getProperties() {
            List<Property<UserRow>> props = new ArrayList<>();
            props.add(new AbstractProperty<UserRow>("Usuario") {
                @Override
                public Object getPropertyValue(UserRow item) { return item.getUsername(); }
            });
            props.add(new AbstractProperty<UserRow>("Roles") {
                @Override
                public Object getPropertyValue(UserRow item) { return item.getRolesLabel(); }
            });
            props.add(new AbstractProperty<UserRow>("Editar") {
                @Override
                public Object getPropertyValue(UserRow item) { return item.getUsername(); }

                @Override
                public boolean isSearchable() { return false; }
            });
            props.add(new AbstractProperty<UserRow>("Quitar") {
                @Override
                public Object getPropertyValue(UserRow item) { return item.getUsername(); }

                @Override
                public boolean isSearchable() { return false; }
            });
            return props;
        }
    }

    private void removeRole(String roleName) {
        try {
            GeoServerRoleStore store = getRoleStore(ROLE_SERVICE_NAME);
            GeoServerRole role = store.getRoleByName(roleName);
            if (role != null) {
                store.removeRole(role);
                store.store();
                pendingRoleObjects.remove(role);
            }
        } catch (IOException e) {
            error("No se pudo quitar el rol: " + e.getMessage());
        }
    }

    private void selectExistingUser(String username) {
        try {
            GeoServerRoleService roleService = getRoleService(ROLE_SERVICE_NAME);
            selectedUsername = username;
            isNewSelection = false;
            pendingRoleObjects = new ArrayList<>(roleService.getRolesForUser(username));
            searchQuery = "";
            searchMatches = new ArrayList<>();
            saveError = false;
            savedFlash = false;
        } catch (IOException e) {
            error("No se pudieron leer los roles del usuario: " + e.getMessage());
        }
    }

    private TreeSet<String> allRoleNames() {
        TreeSet<String> names = new TreeSet<>();
        try {
            GeoServerRoleService roleService = getRoleService(ROLE_SERVICE_NAME);
            for (GeoServerRole role : roleService.getRoles()) {
                names.add(role.getAuthority());
            }
        } catch (IOException e) {
            error("No se pudo leer el catálogo de roles: " + e.getMessage());
        }
        return names;
    }

    private List<GeoServerRole> allRoleObjects() {
        List<GeoServerRole> roles = new ArrayList<>();
        try {
            GeoServerRoleService roleService = getRoleService(ROLE_SERVICE_NAME);
            roles.addAll(new TreeSet<>(roleService.getRoles()));
        } catch (IOException e) {
            error("No se pudo leer el catálogo de roles: " + e.getMessage());
        }
        return roles;
    }

    private Set<String> allUsernames() {
        Set<String> usernames = new LinkedHashSet<>();
        try {
            GeoServerRoleService roleService = getRoleService(ROLE_SERVICE_NAME);
            for (GeoServerRole role : roleService.getRoles()) {
                usernames.addAll(roleService.getUserNamesForRole(role));
            }
        } catch (IOException e) {
            error("No se pudo leer la lista de usuarios: " + e.getMessage());
        }
        return usernames;
    }

    private List<UserRow> loadUserRows() {
        List<UserRow> rows = new ArrayList<>();
        try {
            GeoServerRoleService roleService = getRoleService(ROLE_SERVICE_NAME);
            Map<String, List<String>> byUser = new TreeMap<>();
            for (GeoServerRole role : roleService.getRoles()) {
                for (String username : roleService.getUserNamesForRole(role)) {
                    byUser.computeIfAbsent(username, k -> new ArrayList<>()).add(role.getAuthority());
                }
            }
            for (Map.Entry<String, List<String>> entry : byUser.entrySet()) {
                rows.add(new UserRow(entry.getKey(), String.join(", ", entry.getValue())));
            }
        } catch (IOException e) {
            error("No se pudo leer la lista de usuarios: " + e.getMessage());
        }
        return rows;
    }

    private static String safeTrim(String s) {
        return s == null ? "" : s.trim();
    }
}
