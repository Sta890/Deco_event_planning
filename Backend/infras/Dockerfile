# syntax=docker/dockerfile:1

# Image de développement uniquement : le code source est monté par compose,
# seules les dépendances Maven sont mises en cache dans l'image.
FROM maven:3.9-eclipse-temurin-17 AS dev

WORKDIR /app

# Le montage de compose couvre /app mais pas /root/.m2 : les dépendances
# téléchargées ici restent disponibles au démarrage.
COPY pom.xml ./
RUN mvn -B -q dependency:go-offline

EXPOSE 8070

# spring-boot-devtools (déjà dans le pom) redémarre l'application dès que
# des classes compilées changent dans target/classes.
CMD ["mvn", "-B", "spring-boot:run"]
