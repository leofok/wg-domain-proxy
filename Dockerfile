# Use a minimal base image
FROM alpine:latest

# Install essential runtime tools
RUN apk add --no-cache wireguard-tools bind-tools iproute2 bash

# Set up the application directory
WORKDIR /app

# Copy the startup script
COPY run.sh .
RUN chmod +x ./run.sh

# Create the mount point for configuration
RUN mkdir /config

# Set the command to run on container start
CMD [ "./run.sh" ]
