#See https://aka.ms/customizecontainer to learn how to customize your debug container and how Visual Studio uses this Dockerfile to build your images for faster debugging.

FROM mcr.microsoft.com/dotnet/aspnet:9.0 AS base

# Russian Trusted certificates (Минцифры). iss.moex.com is signed by this chain and
# the Debian image does not trust it, so HTTPS fails with UntrustedRoot.
# The certificates go into the system store, which is what .NET reads through OpenSSL.
# See certs/README.md for the sources and the rotation procedure. The build fails if
# any of the files does not reach /etc/ssl/certs/ca-certificates.crt.
USER root
COPY certs/russian_trusted_root_ca.crt     /usr/local/share/ca-certificates/
COPY certs/russian_trusted_sub_ca_2024.crt /usr/local/share/ca-certificates/
# Legacy 2022 sub-CA, kept until it expires on 2027-03-06.
COPY certs/russian_trusted_sub_ca_2022.crt /usr/local/share/ca-certificates/
RUN update-ca-certificates \
 && test "$(openssl crl2pkcs7 -nocrl -certfile /etc/ssl/certs/ca-certificates.crt \
      | openssl pkcs7 -print_certs -noout | grep -c '^subject=.*Russian Trusted')" \
      -eq "$(ls /usr/local/share/ca-certificates/*.crt | wc -l)"
USER app
WORKDIR /app
EXPOSE 8080
EXPOSE 8081

FROM mcr.microsoft.com/dotnet/sdk:9.0 AS build
ARG BUILD_CONFIGURATION=Release
WORKDIR /src
COPY ["MoexProxy.csproj", "."]
RUN dotnet restore "./MoexProxy.csproj"
COPY . .
WORKDIR "/src/."
RUN dotnet build "./MoexProxy.csproj" -c $BUILD_CONFIGURATION -o /app/build

FROM build AS publish
ARG BUILD_CONFIGURATION=Release
RUN dotnet publish "./MoexProxy.csproj" -c $BUILD_CONFIGURATION -o /app/publish /p:UseAppHost=false

FROM base AS final
WORKDIR /app
COPY --chown=app:app --chmod=755 --from=publish /app/publish .


ENTRYPOINT ["dotnet", "MoexProxy.dll"]