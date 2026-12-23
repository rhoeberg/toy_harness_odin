package main

import "base:runtime"
import "core:net"
import "core:strings"
import "core:fmt"

Message :: struct {
	data: [256]u8,
}


IP_4 :: "127.0.0.1:11434"

Harness_Error :: enum {
	None,
}

Error :: union #shared_nil {
	net.Network_Error,
	net.TCP_Send_Error,
	net.TCP_Recv_Error,
	Harness_Error,
	runtime.Allocator_Error,
}

Role :: enum {
	User,
	Assistent,
}

ROLE_STRING :: [Role]string {
		.User = "user",
		.Assistent = "assistant",
}

Ollama_Message :: struct {
	role: Role,
	content: string,
}

Ollama_Request :: struct {
	model: string,
	stream: bool,
	think: bool,
	messages: [dynamic]Ollama_Message,
}

get_body :: proc(request: Ollama_Request) -> string {
	// write body
	sb_body := strings.builder_make()
	strings.write_string(&sb_body, "{\"model\":\"")
	strings.write_string(&sb_body, request.model)
	strings.write_string(&sb_body, "\"")
	strings.write_string(&sb_body, ", \"stream\":")
	strings.write_string(&sb_body, request.stream ? "true" : "false")
	strings.write_string(&sb_body, ", \"think\":")
	strings.write_string(&sb_body, request.think ? "true" : "false")

	strings.write_string(&sb_body, ", \"messages\":[")
	for msg, i in request.messages {
		strings.write_string(&sb_body, "{")
		strings.write_string(&sb_body, "\"role\":\"")
		strings.write_string(&sb_body, role_string[msg.role])
		strings.write_string(&sb_body, "\"")
		strings.write_string(&sb_body, ",\"content\":\"")
		strings.write_string(&sb_body, msg.content)
		strings.write_string(&sb_body, "\"")
		strings.write_string(&sb_body, "}")
		if i < len(request.messages)-1 {
			strings.write_string(&sb_body, ",")
		}
	}
	strings.write_string(&sb_body, "]}")

	return strings.to_string(sb_body)
}

build_ollama_request :: proc(request: Ollama_Request) -> string {

	body := get_body(request)

	// write
	sb := strings.builder_make()
	strings.write_string(&sb, "POST /api/chat HTTP/1.1\r\n")
	strings.write_string(&sb, "Host: 127.0.0.1:11434\r\n")
	strings.write_string(&sb, "Content-Type: application/json\r\n")
	strings.write_string(&sb, fmt.tprintf("Content-Length: %d\r\n", len(body)))
	strings.write_string(&sb, "Connection: close\r\n")
	strings.write_string(&sb, "\r\n")
	strings.write_string(&sb, body)

	return strings.to_string(sb)
}

send_msg :: proc() -> Error {
	socket := net.dial_tcp(IP_4) or_return
	defer net.close(socket)

	request: Ollama_Request
	request.model = "qwen3:8b"
	request.stream = false
	request.think = true
	append(&request.messages, Ollama_Message{.User, "hello world"})
	request_text := build_ollama_request(request)

	// send 
	amount := net.send_tcp(socket, transmute([]u8)request_text) or_return
	
	answer := strings.builder_make() or_return
	tmp_buf: [4096]u8
	for {
		bytes_read := net.recv_tcp(socket, tmp_buf[:]) or_return
		if bytes_read == 0 do break
		strings.write_bytes(&answer, tmp_buf[:bytes_read])
	}

	// print response
	fmt.println(strings.to_string(answer))

	return nil
}

main :: proc() {
	fmt.println("Hello, world!")

	err := send_msg()
	if err != nil {
		fmt.eprintln("send chat:", err)
	}

}
